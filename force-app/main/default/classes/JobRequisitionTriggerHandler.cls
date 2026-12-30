public with sharing class JobRequisitionTriggerHandler {

    public void run() {
        System.debug(LoggingLevel.INFO, '[JobRequisitionTriggerHandler] ' + Trigger.operationType
            + ', records=' + Trigger.size);

        if (Trigger.isBefore && Trigger.isDelete) {
            SharingRequestPublisher.onRequisitionsBeforeDelete((List<Job_Requisition__c>) Trigger.old);
        }
        if (Trigger.isAfter && Trigger.isUpdate) {
            SharingRequestPublisher.onRequisitionsUpdated(
                (Map<Id, Job_Requisition__c>) Trigger.newMap, (Map<Id, Job_Requisition__c>) Trigger.oldMap);
        }
    }
}