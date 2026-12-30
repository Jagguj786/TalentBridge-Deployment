trigger InterviewTrigger on Interview__c (after insert, after update, after delete) {
    new InterviewTriggerHandler().run();
}