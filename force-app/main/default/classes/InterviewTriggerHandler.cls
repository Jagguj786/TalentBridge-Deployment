public with sharing class InterviewTriggerHandler {

    public void run() {
        System.debug(LoggingLevel.INFO, '[InterviewTriggerHandler] ' + Trigger.operationType
            + ', records=' + Trigger.size);

        if (Trigger.isInsert) {
            SharingRequestPublisher.onInterviewsInserted((List<Interview__c>) Trigger.new);
        }
        if (Trigger.isUpdate) {
            SharingRequestPublisher.onInterviewsUpdated(
                (Map<Id, Interview__c>) Trigger.newMap, (Map<Id, Interview__c>) Trigger.oldMap);
        }
        if (Trigger.isDelete) {
            SharingRequestPublisher.onInterviewsDeleted((List<Interview__c>) Trigger.old);
        }
    }
}