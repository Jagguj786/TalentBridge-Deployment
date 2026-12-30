public without sharing class SharingRequestPublisher {

    private static final String LOG = '[SharingRequestPublisher] ';
    private static final Integer MAX_APPLICATIONS_ON_REQUISITION_DELETE = 2000;

    // ---------------- Job Application ----------------

    public static void onApplicationsInserted(List<Job_Application__c> applications) {
        List<Sharing_Request__e> events = new List<Sharing_Request__e>();
        for (Job_Application__c a : applications) {
            events.add(build(a.Id, null, a.Candidate__c, null, null, 'Job Application inserted'));
        }
        publish(events);
    }

    public static void onApplicationsUpdated(Map<Id, Job_Application__c> newMap, Map<Id, Job_Application__c> oldMap) {
        List<Sharing_Request__e> events = new List<Sharing_Request__e>();
        for (Job_Application__c a : newMap.values()) {
            Job_Application__c before = oldMap.get(a.Id);
            Boolean candidateChanged = a.Candidate__c != before.Candidate__c;
            Boolean requisitionChanged = a.Job_Requisition__c != before.Job_Requisition__c;
            if (candidateChanged || requisitionChanged) {
                events.add(build(a.Id, null, a.Candidate__c,
                    candidateChanged ? before.Candidate__c : null, null, 'Job Application updated'));
            }
        }
        System.debug(LoggingLevel.INFO, LOG + 'Applications updated: ' + newMap.size()
            + ', sharing-relevant: ' + events.size());
        publish(events);
    }

    public static void onApplicationsDeleted(List<Job_Application__c> deleted) {
        List<Sharing_Request__e> events = new List<Sharing_Request__e>();
        for (Job_Application__c a : deleted) {
            events.add(build(a.Id, null, null, a.Candidate__c, null, 'Job Application deleted'));
        }
        publish(events);
    }

    // ---------------- Interview ----------------

    public static void onInterviewsInserted(List<Interview__c> interviews) {
        publishForInterviewApplications(interviews, 'Interview inserted');
    }

    public static void onInterviewsDeleted(List<Interview__c> deleted) {
        publishForInterviewApplications(deleted, 'Interview deleted');
    }

    public static void onInterviewsUpdated(Map<Id, Interview__c> newMap, Map<Id, Interview__c> oldMap) {
        Set<Id> lookupIds = new Set<Id>();
        List<Interview__c> applicationChanged = new List<Interview__c>();
        List<Interview__c> interviewerChanged = new List<Interview__c>();
        for (Interview__c iv : newMap.values()) {
            Interview__c before = oldMap.get(iv.Id);
            if (iv.Job_Application__c != before.Job_Application__c) {
                applicationChanged.add(iv);
                lookupIds.add(iv.Job_Application__c);
                lookupIds.add(before.Job_Application__c);
            } else if (iv.Interviewer__c != before.Interviewer__c) {
                interviewerChanged.add(iv);
                lookupIds.add(iv.Job_Application__c);
            }
        }
        System.debug(LoggingLevel.INFO, LOG + 'Interviews updated: ' + newMap.size()
            + ', application changed: ' + applicationChanged.size()
            + ', interviewer changed: ' + interviewerChanged.size());
        if (lookupIds.isEmpty()) {
            return;
        }

        Map<Id, Id> candidateByApplication = candidateByApplication(lookupIds);
        List<Sharing_Request__e> events = new List<Sharing_Request__e>();
        for (Interview__c iv : applicationChanged) {
            Id previousApplicationId = oldMap.get(iv.Id).Job_Application__c;
            events.add(build(iv.Job_Application__c, previousApplicationId,
                candidateByApplication.get(iv.Job_Application__c),
                candidateByApplication.get(previousApplicationId), null, 'Interview application changed'));
        }
        Set<Id> done = new Set<Id>();
        for (Interview__c iv : interviewerChanged) {
            if (done.add(iv.Job_Application__c)) {
                events.add(build(iv.Job_Application__c, null,
                    candidateByApplication.get(iv.Job_Application__c), null, null, 'Interviewer changed'));
            }
        }
        publish(events);
    }

    // ---------------- Job Requisition ----------------

    public static void onRequisitionsUpdated(Map<Id, Job_Requisition__c> newMap, Map<Id, Job_Requisition__c> oldMap) {
        Set<Id> changed = new Set<Id>();
        for (Job_Requisition__c r : newMap.values()) {
            if (r.Hiring_Manager__c != oldMap.get(r.Id).Hiring_Manager__c) {
                changed.add(r.Id);
            }
        }
        if (changed.isEmpty()) {
            return;
        }
        // Only requisitions that actually have applications need an event
        List<Sharing_Request__e> events = new List<Sharing_Request__e>();
        for (AggregateResult ar : [SELECT Job_Requisition__c reqId FROM Job_Application__c
                                    WHERE Job_Requisition__c IN :changed GROUP BY Job_Requisition__c]) {
            events.add(build(null, null, null, null, (Id) ar.get('reqId'), 'Job Requisition updated'));
        }
        System.debug(LoggingLevel.INFO, LOG + 'Hiring manager changed on ' + changed.size()
            + ' requisitions, ' + events.size() + ' have applications');
        publish(events);
    }

    // Runs BEFORE delete, while the applications still point at the requisition
    public static void onRequisitionsBeforeDelete(List<Job_Requisition__c> toDelete) {
        Set<Id> requisitionIds = new Map<Id, Job_Requisition__c>(toDelete).keySet();
        List<Sharing_Request__e> events = new List<Sharing_Request__e>();
        for (Job_Application__c a : [SELECT Id, Candidate__c, Job_Requisition__c FROM Job_Application__c
                                      WHERE Job_Requisition__c IN :requisitionIds
                                      LIMIT :MAX_APPLICATIONS_ON_REQUISITION_DELETE]) {
            events.add(build(a.Id, null, a.Candidate__c, null, a.Job_Requisition__c, 'Job Requisition deleted'));
        }
        System.debug(LoggingLevel.INFO, LOG + 'Requisitions being deleted: ' + requisitionIds.size()
            + ', applications affected: ' + events.size());
        publish(events);
    }

    // ---------------- helpers ----------------

    private static void publishForInterviewApplications(List<Interview__c> interviews, String source) {
        Set<Id> applicationIds = new Set<Id>();
        for (Interview__c iv : interviews) {
            if (iv.Job_Application__c != null) {
                applicationIds.add(iv.Job_Application__c);
            }
        }
        Map<Id, Id> candidateByApplication = candidateByApplication(applicationIds);
        List<Sharing_Request__e> events = new List<Sharing_Request__e>();
        for (Id applicationId : applicationIds) {
            events.add(build(applicationId, null, candidateByApplication.get(applicationId), null, null, source));
        }
        publish(events);
    }

    // The interview only knows its application, so look up the candidate (system mode: the user may not see it)
    private static Map<Id, Id> candidateByApplication(Set<Id> applicationIds) {
        Map<Id, Id> result = new Map<Id, Id>();
        if (applicationIds.isEmpty()) {
            return result;
        }
        for (Job_Application__c a : [SELECT Id, Candidate__c FROM Job_Application__c WHERE Id IN :applicationIds]) {
            result.put(a.Id, a.Candidate__c);
        }
        return result;
    }

    private static Sharing_Request__e build(Id applicationId, Id previousApplicationId, Id candidateId,
                                            Id previousCandidateId, Id requisitionId, String source) {
        return new Sharing_Request__e(
            Application_Id__c = applicationId == null ? null : String.valueOf(applicationId),
            Previous_Application_Id__c = previousApplicationId == null ? null : String.valueOf(previousApplicationId),
            Candidate_Id__c = candidateId == null ? null : String.valueOf(candidateId),
            Previous_Candidate_Id__c = previousCandidateId == null ? null : String.valueOf(previousCandidateId),
            Job_Requisition_Id__c = requisitionId == null ? null : String.valueOf(requisitionId),
            Source__c = source
        );
    }

    private static void publish(List<Sharing_Request__e> events) {
        if (events.isEmpty()) {
            return;
        }
        List<Database.SaveResult> results = EventBus.publish(events);
        Integer failed = 0;
        for (Database.SaveResult r : results) {
            if (!r.isSuccess()) {
                failed++;
                System.debug(LoggingLevel.ERROR, LOG + 'Publish failed: ' + r.getErrors()[0].getMessage());
            }
        }
        System.debug(LoggingLevel.INFO, LOG + 'Published ' + (events.size() - failed) + ' of '
            + events.size() + ' sharing requests');
    }
}