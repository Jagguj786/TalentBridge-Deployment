public without sharing class SharingRequestSubscriber {

    private static final String LOG = '[SharingRequestSubscriber] ';
    private static final Integer MAX_RETRIES = 3;
    private static final Integer MAX_EXPANDED_APPLICATIONS = 2000;

    public static void process(List<Sharing_Request__e> events) {
        Set<Id> applicationIds = new Set<Id>();
        Set<Id> candidateIds = new Set<Id>();
        Set<Id> requisitionIds = new Set<Id>();
        for (Sharing_Request__e e : events) {
            addId(applicationIds, e.Application_Id__c);
            addId(applicationIds, e.Previous_Application_Id__c);
            addId(candidateIds, e.Candidate_Id__c);
            addId(candidateIds, e.Previous_Candidate_Id__c);
            addId(requisitionIds, e.Job_Requisition_Id__c);
        }

        // The username printed here proves which user the trigger really runs as
        System.debug(LoggingLevel.INFO, LOG + 'Running as ' + UserInfo.getUserName()
            + ' | events=' + events.size() + ', applications=' + applicationIds.size()
            + ', candidates=' + candidateIds.size() + ', requisitions=' + requisitionIds.size());

        try {
            expandRequisitions(requisitionIds, applicationIds, candidateIds);
            JobApplicationSharingService.recalculate(applicationIds, candidateIds);
        } catch (Exception ex) {
            handleFailure(ex, applicationIds, candidateIds);
        }
    }

    // A requisition event only carries the requisition: find its applications and their candidates
    private static void expandRequisitions(Set<Id> requisitionIds, Set<Id> applicationIds, Set<Id> candidateIds) {
        if (requisitionIds.isEmpty()) {
            return;
        }
        Integer expanded = 0;
        for (Job_Application__c a : [SELECT Id, Candidate__c FROM Job_Application__c
                                      WHERE Job_Requisition__c IN :requisitionIds
                                      LIMIT :MAX_EXPANDED_APPLICATIONS]) {
            applicationIds.add(a.Id);
            if (a.Candidate__c != null) {
                candidateIds.add(a.Candidate__c);
            }
            expanded++;
        }
        System.debug(LoggingLevel.INFO, LOG + 'Expanded ' + requisitionIds.size() + ' requisitions into '
            + expanded + ' applications');
        if (expanded >= MAX_EXPANDED_APPLICATIONS) {
            insert new Audit_Log__c(Context__c = 'SharingRequestSubscriber',
                Message__c = 'Requisition expansion hit the ' + MAX_EXPANDED_APPLICATIONS
                    + ' application cap. Run the backfill script to finish. Requisitions: ' + requisitionIds);
        }
    }

    private static void handleFailure(Exception ex, Set<Id> applicationIds, Set<Id> candidateIds) {
        EventBus.TriggerContext ctx = EventBus.TriggerContext.currentContext();
        Integer retries = ctx == null ? MAX_RETRIES : ctx.retries;
        System.debug(LoggingLevel.ERROR, LOG + 'Failed (retry ' + retries + '): '
            + ex.getTypeName() + ': ' + ex.getMessage());
        if (retries < MAX_RETRIES) {
            throw new EventBus.RetryableException('Sharing recalculation failed, retrying: ' + ex.getMessage());
        }
        insert new Audit_Log__c(
            Context__c = 'SharingRequestSubscriber',
            Message__c = ('Gave up after ' + retries + ' retries. ' + ex.getTypeName() + ': ' + ex.getMessage()
                + ' | applications=' + applicationIds + ' | candidates=' + candidateIds).left(32000));
    }

    private static void addId(Set<Id> target, String value) {
        if (String.isBlank(value)) {
            return;
        }
        try {
            target.add(Id.valueOf(value));
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, LOG + 'Ignoring invalid id: ' + value);
        }
    }
}