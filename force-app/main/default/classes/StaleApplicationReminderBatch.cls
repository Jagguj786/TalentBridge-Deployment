public with sharing class StaleApplicationReminderBatch implements Database.Batchable<SObject>, Schedulable  {

    public Database.QueryLocator start(Database.BatchableContext bc) {
        System.debug(LoggingLevel.INFO, '[StaleApplicationReminderBatch] start()');
        return Database.getQueryLocator([
            SELECT Id, Job_Requisition__r.Hiring_Manager__r.Email, Applied_Date__c
            FROM Job_Application__c
            WHERE Status__c = 'Screening'
              AND Applied_Date__c <= :Date.today().addDays(-7)
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Job_Application__c> scope) {
        System.debug(LoggingLevel.INFO, '[StaleApplicationReminderBatch] execute() chunk size: ' + scope.size());
        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        for (Job_Application__c app : scope) {
            if (app.Job_Requisition__r?.Hiring_Manager__r?.Email == null)
            {
            System.debug(LoggingLevel.WARN, '[StaleApplicationReminderBatch] No hiring manager email for ' + app.Id);
            continue;
            }
            Messaging.SingleEmailMessage msg = new Messaging.SingleEmailMessage();
            msg.setToAddresses(new String[]{ app.Job_Requisition__r.Hiring_Manager__r.Email });
            msg.setSubject('Application stuck in Screening for 7+ days');
            msg.setPlainTextBody('Application ' + app.Id + ' has been in Screening since ' + app.Applied_Date__c);
            emails.add(msg);
        }
        System.debug(LoggingLevel.INFO, '[StaleApplicationReminderBatch] Emails queued: ' + emails.size());
        if (!emails.isEmpty()) Messaging.sendEmail(emails, false);
    }

    public void finish(Database.BatchableContext bc) 
    {
        System.debug(LoggingLevel.INFO, '[StaleApplicationReminderBatch] finish() for job ' + bc.getJobId());
    }

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new StaleApplicationReminderBatch(), 200);
    }
}