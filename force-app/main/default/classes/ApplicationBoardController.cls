public with sharing class ApplicationBoardController {

    private static final String LOG = '[ApplicationBoardController] ';
    private static final Set<String> CLOSED_STATUSES = new Set<String>{ 'Hired', 'Rejected' };

    // cacheable=true is required for @wire; the LWC calls refreshApex after every save
    @AuraEnabled(cacheable=true)
    public static List<Job_Application__c> getOpenApplications(String searchKey) {
        String term = String.isBlank(searchKey) ? '' : searchKey.trim();
        String pattern = '%' + term + '%';
        System.debug(LoggingLevel.INFO, LOG + 'getOpenApplications searchKey="' + term + '"');

        List<Job_Application__c> rows = [
            SELECT Id, Name, Status__c, Applied_Date__c,
                   Candidate__r.First_Name__c, Candidate__r.Last_Name__c,
                   Candidate__r.Resume_Score__c,
                   Job_Requisition__r.Title__c
            FROM Job_Application__c
            WHERE Status__c NOT IN :CLOSED_STATUSES
              AND (Candidate__r.Last_Name__c LIKE :pattern
                   OR Candidate__r.First_Name__c LIKE :pattern
                   OR Job_Requisition__r.Title__c LIKE :pattern)
            WITH USER_MODE
            ORDER BY Applied_Date__c DESC, CreatedDate DESC
            LIMIT 100
        ];
        System.debug(LoggingLevel.INFO, LOG + 'Returning ' + rows.size() + ' applications');
        return rows;
    }

    @AuraEnabled
    public static void updateApplicationStatus(Id applicationId, String newStatus, String rejectionReason) {
        System.debug(LoggingLevel.INFO, LOG + 'updateApplicationStatus id=' + applicationId
            + ', newStatus=' + newStatus + ', hasReason=' + String.isNotBlank(rejectionReason));

        if (applicationId == null || String.isBlank(newStatus)) {
            throw friendly('Application and new status are required.');
        }

        Job_Application__c app = new Job_Application__c(Id = applicationId, Status__c = newStatus);
        if (newStatus == 'Rejected') {
            app.Rejection_Reason__c = rejectionReason;
        }

        try {
            // "as user" enforces the caller's object and field permissions.
            // The Phase 6 trigger and the Phase 1 validation rules run as part of this update.
            update as user app;
            System.debug(LoggingLevel.INFO, LOG + 'Updated ' + applicationId + ' to ' + newStatus);
        } catch (DmlException e) {
            String msg = e.getDmlMessage(0);
            System.debug(LoggingLevel.WARN, LOG + 'Update failed: ' + msg);
            throw friendly(msg);
        }
    }

    // AuraHandledException shows "Script-thrown exception" unless the message is set explicitly
    private static AuraHandledException friendly(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}