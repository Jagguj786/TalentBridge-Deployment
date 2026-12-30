public without sharing class JobApplicationSharingService {

    private static final String LOG = '[JobApplicationSharingService] ';
    private static final String APP_REASON = Schema.Job_Application__Share.RowCause.Hiring_Team_Access__c;
    private static final String CANDIDATE_REASON = Schema.Candidate__Share.RowCause.Hiring_Team_Access__c;

    public static void recalculate(Set<Id> applicationIds, Set<Id> candidateIds) {
        System.debug(LoggingLevel.INFO, LOG + 'recalculate: applications=' + applicationIds.size()
            + ', candidates=' + candidateIds.size());

        // 1. Every candidate that is affected
        Set<Id> allCandidateIds = new Set<Id>(candidateIds);
        for (Job_Application__c a : [SELECT Candidate__c FROM Job_Application__c WHERE Id IN :applicationIds]) {
            if (a.Candidate__c != null) {
                allCandidateIds.add(a.Candidate__c);
            }
        }

        // 2. The named applications, plus every application of those candidates
        Map<Id, Job_Application__c> apps = new Map<Id, Job_Application__c>([
            SELECT Id, OwnerId, Candidate__c, Candidate__r.OwnerId, Job_Requisition__r.Hiring_Manager__c
            FROM Job_Application__c
            WHERE Id IN :applicationIds OR Candidate__c IN :allCandidateIds
        ]);

        // 3. Interviewers on those applications (current data, so removals are picked up)
        Map<Id, Set<Id>> interviewersByApp = new Map<Id, Set<Id>>();
        for (Interview__c iv : [SELECT Job_Application__c, Interviewer__c FROM Interview__c
                                 WHERE Job_Application__c IN :apps.keySet() AND Interviewer__c != null]) {
            if (!interviewersByApp.containsKey(iv.Job_Application__c)) {
                interviewersByApp.put(iv.Job_Application__c, new Set<Id>());
            }
            interviewersByApp.get(iv.Job_Application__c).add(iv.Interviewer__c);
        }

        // 4. Who should have access
        Map<Id, Set<Id>> wantedByApp = new Map<Id, Set<Id>>();
        Map<Id, Set<Id>> wantedByCandidate = new Map<Id, Set<Id>>();
        for (Id candidateId : allCandidateIds) {
            wantedByCandidate.put(candidateId, new Set<Id>());   // stays empty if no applications are left
        }
        for (Job_Application__c a : apps.values()) {
            Set<Id> users = new Set<Id>();
            Id hiringManagerId = a.Job_Requisition__r?.Hiring_Manager__c;
            if (hiringManagerId != null) {
                users.add(hiringManagerId);
            }
            if (interviewersByApp.containsKey(a.Id)) {
                users.addAll(interviewersByApp.get(a.Id));
            }
            if (a.Candidate__c != null && wantedByCandidate.containsKey(a.Candidate__c)) {
                Set<Id> forCandidate = wantedByCandidate.get(a.Candidate__c);
                forCandidate.addAll(users);
                forCandidate.remove(a.Candidate__r.OwnerId);   // owners already have full access
            }
            users.remove(a.OwnerId);
            wantedByApp.put(a.Id, users);
        }

        // 5. Who has it now (only this feature's shares)
        List<Job_Application__Share> existingApp = [
            SELECT Id, ParentId, UserOrGroupId FROM Job_Application__Share
            WHERE ParentId IN :wantedByApp.keySet() AND RowCause = :APP_REASON];
        List<Candidate__Share> existingCandidate = [
            SELECT Id, ParentId, UserOrGroupId FROM Candidate__Share
            WHERE ParentId IN :wantedByCandidate.keySet() AND RowCause = :CANDIDATE_REASON];

        // 6. Reconcile: delete what is no longer wanted, insert what is missing
        List<SObject> appInserts = new List<SObject>();
        List<SObject> appDeletes = new List<SObject>();
        Set<String> appHave = new Set<String>();
        for (Job_Application__Share s : existingApp) {
            Set<Id> wanted = wantedByApp.get(s.ParentId);
            if (wanted != null && wanted.contains(s.UserOrGroupId)) {
                appHave.add(s.ParentId + '-' + s.UserOrGroupId);
            } else {
                appDeletes.add(s);
            }
        }
        for (Id appId : wantedByApp.keySet()) {
            for (Id userId : wantedByApp.get(appId)) {
                if (!appHave.contains(appId + '-' + userId)) {
                    appInserts.add(new Job_Application__Share(ParentId = appId, UserOrGroupId = userId,
                        AccessLevel = 'Edit', RowCause = APP_REASON));
                }
            }
        }

        List<SObject> candidateInserts = new List<SObject>();
        List<SObject> candidateDeletes = new List<SObject>();
        Set<String> candidateHave = new Set<String>();
        for (Candidate__Share s : existingCandidate) {
            Set<Id> wanted = wantedByCandidate.get(s.ParentId);
            if (wanted != null && wanted.contains(s.UserOrGroupId)) {
                candidateHave.add(s.ParentId + '-' + s.UserOrGroupId);
            } else {
                candidateDeletes.add(s);
            }
        }
        for (Id candidateId : wantedByCandidate.keySet()) {
            for (Id userId : wantedByCandidate.get(candidateId)) {
                if (!candidateHave.contains(candidateId + '-' + userId)) {
                    candidateInserts.add(new Candidate__Share(ParentId = candidateId, UserOrGroupId = userId,
                        AccessLevel = 'Read', RowCause = CANDIDATE_REASON));
                }
            }
        }

        apply(appInserts, appDeletes, 'Job_Application__Share');
        apply(candidateInserts, candidateDeletes, 'Candidate__Share');
    }

    private static void apply(List<SObject> inserts, List<SObject> deletes, String label) {
        if (inserts.isEmpty() && deletes.isEmpty()) {
            System.debug(LoggingLevel.INFO, LOG + label + ': already up to date');
            return;
        }
        if (!deletes.isEmpty()) {
            List<Database.DeleteResult> results = Database.delete(deletes, false);
            Integer removed = 0;
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    removed++;
                } else {
                    System.debug(LoggingLevel.WARN, LOG + label + ' delete failed for ' + deletes[i].get('ParentId')
                        + ': ' + results[i].getErrors()[0].getMessage());
                }
            }
            System.debug(LoggingLevel.INFO, LOG + label + ': removed ' + removed + ' of ' + deletes.size());
        }
        if (!inserts.isEmpty()) {
            List<Database.SaveResult> results = Database.insert(inserts, false);
            Integer saved = 0;
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    saved++;
                } else {
                    System.debug(LoggingLevel.WARN, LOG + label + ' insert failed for ' + inserts[i].get('ParentId')
                        + ': ' + results[i].getErrors()[0].getMessage());
                }
            }
            System.debug(LoggingLevel.INFO, LOG + label + ': added ' + saved + ' of ' + inserts.size());
        }
    }
}