public with sharing class JobApplicationService {
    @TestVisible private static Boolean skipScoring = false;

    public static void preventDuplicateApplications(List<Job_Application__c> apps) {
        System.debug(LoggingLevel.INFO, '[JobApplicationService] preventDuplicateApplications: incoming=' + apps.size());
        Set<Id> candidateIds = new Set<Id>();
        Set<Id> reqIds = new Set<Id>();
        for (Job_Application__c a : apps) {
            if (a.Candidate__c != null) candidateIds.add(a.Candidate__c);
            if (a.Job_Requisition__c != null) reqIds.add(a.Job_Requisition__c);
        }
        System.debug(LoggingLevel.DEBUG, '[JobApplicationService] candidateIds=' + candidateIds + ', reqIds=' + reqIds);

        Set<String> existingKeys = new Set<String>();
        for (Job_Application__c existing : [
            SELECT Candidate__c, Job_Requisition__c
            FROM Job_Application__c
            WHERE Candidate__c IN :candidateIds
              AND Job_Requisition__c IN :reqIds
              AND Status__c != 'Rejected'
            WITH USER_MODE
        ]) {
            existingKeys.add(existing.Candidate__c + '-' + existing.Job_Requisition__c);
        }

        System.debug(LoggingLevel.INFO, '[JobApplicationService] Existing active applications found=' + existingKeys.size());

        Integer blocked = 0;
        for (Job_Application__c a : apps) {
            String key = a.Candidate__c + '-' + a.Job_Requisition__c;
            if (existingKeys.contains(key)) {
                System.debug(LoggingLevel.WARN, '[JobApplicationService] Duplicate blocked for key=' + key);
                a.addError('This candidate already has an active application for this requisition.');
                blocked++;
            }
        }
        System.debug(LoggingLevel.INFO, '[JobApplicationService] Done. Blocked=' + blocked + ', allowed=' + (apps.size() - blocked));
        System.debug(LoggingLevel.DEBUG, '[JobApplicationService] SOQL queries used so far=' + Limits.getQueries());
    }

    public static void cascadeStatusToInterviews(
        Map<Id, Job_Application__c> newMap, Map<Id, Job_Application__c> oldMap
    ) {
        Set<Id> rejectedAppIds = new Set<Id>();
        for (Job_Application__c a : newMap.values()) {
            Job_Application__c old = oldMap.get(a.Id);
            if (a.Status__c == 'Rejected' && old.Status__c != 'Rejected') {
                rejectedAppIds.add(a.Id);
            }
        }
        if (rejectedAppIds.isEmpty()) return;

        List<Interview__c> toCancel = [
            SELECT Id, Outcome__c
            FROM Interview__c
            WHERE Job_Application__c IN :rejectedAppIds
              AND Outcome__c = 'Pending'
            WITH USER_MODE
        ];
        for (Interview__c i : toCancel) i.Outcome__c = 'Fail';
        System.debug(LoggingLevel.INFO, '[JobApplicationService] Rejected apps=' + rejectedAppIds.size() + ', interviews to cancel=' + toCancel.size());
        if (!toCancel.isEmpty() && Schema.sObjectType.Interview__c.isUpdateable()) {
            update toCancel;
        }
    }

    // NEW — added for the next phase, not used yet:
    // public static void enqueueResumeScoring(List<Job_Application__c> apps) { ... }
    public static void enqueueResumeScoring(List<Job_Application__c> apps) {
       
    //Added this for CarrerSiteApplicationAPI Test Class
    if (skipScoring) {
    System.debug(LoggingLevel.INFO, '[JobApplicationService] Scoring skipped (test flag)');
    return;
    }

    Set<Id> candidateIds = new Set<Id>();
    for (Job_Application__c a : apps) {
        if (a.Candidate__c != null) candidateIds.add(a.Candidate__c);
    }

    if (candidateIds.isEmpty()) {
        System.debug(LoggingLevel.INFO, '[JobApplicationService] No candidates to score');
        return;
    }
    if (System.isFuture() || System.isBatch() || System.isQueueable()) {
        System.debug(LoggingLevel.WARN, '[JobApplicationService] Already in async context, skipping enqueue');
        return;
    }

    Id jobId = System.enqueueJob(new ResumeScoringQueueable(candidateIds));
    System.debug(LoggingLevel.INFO, '[JobApplicationService] Enqueued scoring job ' + jobId
        + ' for ' + candidateIds.size() + ' candidates');
    }
}