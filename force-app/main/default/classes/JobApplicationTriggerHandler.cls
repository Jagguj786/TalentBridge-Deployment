public with sharing class JobApplicationTriggerHandler {

    public void run() {
        System.debug(LoggingLevel.INFO, '[JobApplicationTriggerHandler] ' + Trigger.operationType
            + ', records=' + Trigger.size);

        if (Trigger.isBefore && Trigger.isInsert) {
            JobApplicationService.preventDuplicateApplications(Trigger.new);
        }
        if (Trigger.isAfter && Trigger.isInsert) {
            SharingRequestPublisher.onApplicationsInserted((List<Job_Application__c>) Trigger.new);
            JobApplicationService.enqueueResumeScoring(Trigger.new);   // resume scoring is unchanged
        }
        if (Trigger.isAfter && Trigger.isUpdate) {
            Map<Id, Job_Application__c> newMap = (Map<Id, Job_Application__c>) Trigger.newMap;
            Map<Id, Job_Application__c> oldMap = (Map<Id, Job_Application__c>) Trigger.oldMap;
            JobApplicationService.cascadeStatusToInterviews(newMap, oldMap);
            SharingRequestPublisher.onApplicationsUpdated(newMap, oldMap);
        }
        if (Trigger.isAfter && Trigger.isDelete) {
            SharingRequestPublisher.onApplicationsDeleted((List<Job_Application__c>) Trigger.old);
        }
    }
}