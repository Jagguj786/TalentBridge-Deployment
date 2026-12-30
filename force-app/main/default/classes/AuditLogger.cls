public with sharing class AuditLogger {
    @future
    public static void logAsync(String context, String message) {
        if (Schema.sObjectType.Audit_Log__c.isCreateable()) {
            insert new Audit_Log__c(Context__c = context, Message__c = message);
        }
    }
}