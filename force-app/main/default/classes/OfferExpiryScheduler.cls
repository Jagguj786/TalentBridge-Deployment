public with sharing class OfferExpiryScheduler implements Schedulable {
    public void execute(SchedulableContext sc) {
        if (sc != null) 
        {
        System.debug(LoggingLevel.INFO,
            '[OfferExpiryScheduler] Scheduled Job ID: ' + sc.getTriggerId()
        );
        } else {
        System.debug(LoggingLevel.INFO,
            '[OfferExpiryScheduler] Manual Execution'
        );
        }
        System.debug(LoggingLevel.INFO,
            '[OfferExpiryScheduler] Running User: ' + UserInfo.getUserName()
        );

        System.debug(LoggingLevel.INFO,
            '[OfferExpiryScheduler] Running User Id: ' + UserInfo.getUserId()
        );

        System.debug(LoggingLevel.INFO,
            '[OfferExpiryScheduler] Today Date: ' + Date.today()
        );
        System.debug(LoggingLevel.INFO, '[OfferExpiryScheduler] Running');
        List<Offer__c> expired = [
            SELECT Id, Status__c,Expiry_Date__c FROM Offer__c
            WHERE Status__c = 'Sent' AND Expiry_Date__c < TODAY
            WITH USER_MODE
        ];
        System.debug(LoggingLevel.INFO, '[OfferExpiryScheduler] Expired offers found: ' + expired.size());
        for (Offer__c o : expired) 
        {
            System.debug(LoggingLevel.INFO,
                '[OfferExpiryScheduler] Found Offer => Id=' + o.Id +
                ', Status=' + o.Status__c +
                ', Expiry_Date=' + o.Expiry_Date__c
            );

            o.Status__c = 'Expired';
        }
        if (!expired.isEmpty() && Schema.sObjectType.Offer__c.isUpdateable()) {

            System.debug(LoggingLevel.INFO,
                '[OfferExpiryScheduler] Updating ' + expired.size() + ' records'
            );

            update expired;
        }
        else {
            System.debug(LoggingLevel.INFO,
                '[OfferExpiryScheduler] No records updated'
            );
        }
    }
}