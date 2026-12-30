trigger JobRequisitionTrigger on Job_Requisition__c (before delete, after update) {
    new JobRequisitionTriggerHandler().run();
}