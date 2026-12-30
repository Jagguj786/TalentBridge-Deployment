trigger SharingRequestTrigger on Sharing_Request__e (after insert) {
    SharingRequestSubscriber.process(Trigger.new);
}