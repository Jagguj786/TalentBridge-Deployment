@isTest
private class JobApplicationSharingServiceTest {

    private static User otherUser() {
        List<User> users = [
            SELECT Id FROM User
            WHERE IsActive = true AND UserType = 'Standard' AND Id != :UserInfo.getUserId()
            LIMIT 1
        ];
        System.assert(!users.isEmpty(), 'This test needs a second active standard user in the org');
        return users[0];
    }

    private static Job_Application__c makeApplication(Id hiringManagerId, String lastName) {
        Job_Requisition__c req = new Job_Requisition__c(
            Title__c = 'Sharing Req', Status__c = 'Open', Openings__c = 1, Hiring_Manager__c = hiringManagerId);
        insert req;
        Candidate__c cand = new Candidate__c(
            Last_Name__c = lastName, Email__c = lastName.toLowerCase() + '@example.com');
        insert cand;
        Job_Application__c app = new Job_Application__c(
            Candidate__c = cand.Id, Job_Requisition__c = req.Id, Status__c = 'New');
        insert app;
        return app;
    }

    private static Set<Id> appShareUsers(Id appId) {
        Set<Id> users = new Set<Id>();
        for (Job_Application__Share s : [SELECT UserOrGroupId FROM Job_Application__Share
                                          WHERE ParentId = :appId AND RowCause = 'Hiring_Team_Access__c']) {
            users.add(s.UserOrGroupId);
        }
        return users;
    }

    private static Set<Id> candidateShareUsers(Id candidateId) {
        Set<Id> users = new Set<Id>();
        for (Candidate__Share s : [SELECT UserOrGroupId FROM Candidate__Share
                                    WHERE ParentId = :candidateId AND RowCause = 'Hiring_Team_Access__c']) {
            users.add(s.UserOrGroupId);
        }
        return users;
    }

    @isTest
    static void testHiringManagerGetsAccessOnceTheEventIsDelivered() {
        JobApplicationService.skipScoring = true;
        User hm = otherUser();

        Job_Application__c app = makeApplication(hm.Id, 'EventOne');
        Test.getEventBus().deliver();

        System.assert(appShareUsers(app.Id).contains(hm.Id), 'Hiring manager should be shared on the application');
        System.assertEquals('Edit', [SELECT AccessLevel FROM Job_Application__Share
            WHERE ParentId = :app.Id AND UserOrGroupId = :hm.Id AND RowCause = 'Hiring_Team_Access__c'].AccessLevel);
        System.assert(candidateShareUsers(app.Candidate__c).contains(hm.Id), 'Hiring manager should be shared on the candidate');
        System.assertEquals('Read', [SELECT AccessLevel FROM Candidate__Share
            WHERE ParentId = :app.Candidate__c AND UserOrGroupId = :hm.Id AND RowCause = 'Hiring_Team_Access__c'].AccessLevel);
    }

    @isTest
    static void testNoShareWhenHiringManagerOwnsTheRecord() {
        JobApplicationService.skipScoring = true;

        Job_Application__c app = makeApplication(UserInfo.getUserId(), 'OwnerHm');
        Test.getEventBus().deliver();

        System.assertEquals(0, appShareUsers(app.Id).size(), 'The owner already has full access');
        System.assertEquals(0, candidateShareUsers(app.Candidate__c).size());
    }

    @isTest
    static void testInterviewerGetsAccessThenLosesItWhenReplaced() {
        JobApplicationService.skipScoring = true;
        User interviewer = otherUser();
        Job_Application__c app = makeApplication(UserInfo.getUserId(), 'InterviewOne');

        Interview__c iv = new Interview__c(
            Job_Application__c = app.Id, Interviewer__c = interviewer.Id,
            Scheduled__c = Datetime.now().addDays(2), Interview_Type__c = 'Technical');
        insert iv;
        Test.getEventBus().deliver();
        System.assert(appShareUsers(app.Id).contains(interviewer.Id), 'Interviewer should get the application');
        System.assert(candidateShareUsers(app.Candidate__c).contains(interviewer.Id), 'Interviewer should get the candidate');

        update new Interview__c(Id = iv.Id, Interviewer__c = UserInfo.getUserId());
        Test.getEventBus().deliver();
        System.assert(!appShareUsers(app.Id).contains(interviewer.Id), 'Old interviewer should lose the application');
        System.assert(!candidateShareUsers(app.Candidate__c).contains(interviewer.Id), 'Old interviewer should lose the candidate');
    }

    @isTest
    static void testDeletingTheInterviewRemovesAccess() {
        JobApplicationService.skipScoring = true;
        User interviewer = otherUser();
        Job_Application__c app = makeApplication(UserInfo.getUserId(), 'InterviewTwo');

        Interview__c iv = new Interview__c(
            Job_Application__c = app.Id, Interviewer__c = interviewer.Id,
            Scheduled__c = Datetime.now().addDays(2), Interview_Type__c = 'Final');
        insert iv;
        Test.getEventBus().deliver();
        System.assert(appShareUsers(app.Id).contains(interviewer.Id));

        delete iv;
        Test.getEventBus().deliver();
        System.assert(!appShareUsers(app.Id).contains(interviewer.Id), 'No interview left, so no access needed');
    }

    @isTest
    static void testChangingTheCandidateMovesTheCandidateShare() {
        JobApplicationService.skipScoring = true;
        User hm = otherUser();
        Job_Application__c app = makeApplication(hm.Id, 'FirstCandidate');
        Test.getEventBus().deliver();
        Id firstCandidateId = app.Candidate__c;
        System.assert(candidateShareUsers(firstCandidateId).contains(hm.Id));

        Candidate__c second = new Candidate__c(Last_Name__c = 'SecondCandidate', Email__c = 'secondcandidate@example.com');
        insert second;
        update new Job_Application__c(Id = app.Id, Candidate__c = second.Id);
        Test.getEventBus().deliver();

        System.assert(!candidateShareUsers(firstCandidateId).contains(hm.Id), 'Old candidate should no longer be shared');
        System.assert(candidateShareUsers(second.Id).contains(hm.Id), 'New candidate should be shared');
    }

    @isTest
    static void testChangingTheHiringManagerMovesTheShares() {
        JobApplicationService.skipScoring = true;
        User hm = otherUser();
        Job_Application__c app = makeApplication(UserInfo.getUserId(), 'HmChange');
        Test.getEventBus().deliver();
        System.assert(!appShareUsers(app.Id).contains(hm.Id));

        update new Job_Requisition__c(Id = app.Job_Requisition__c, Hiring_Manager__c = hm.Id);
        Test.getEventBus().deliver();
        System.assert(appShareUsers(app.Id).contains(hm.Id), 'New hiring manager should get the application');
        System.assert(candidateShareUsers(app.Candidate__c).contains(hm.Id), 'New hiring manager should get the candidate');

        update new Job_Requisition__c(Id = app.Job_Requisition__c, Hiring_Manager__c = UserInfo.getUserId());
        Test.getEventBus().deliver();
        System.assert(!appShareUsers(app.Id).contains(hm.Id), 'Old hiring manager should lose access');
    }

    @isTest
    static void testHiringManagerChangeWithoutApplicationsIsHarmless() {
        User hm = otherUser();
        Job_Requisition__c req = new Job_Requisition__c(
            Title__c = 'No Applications', Status__c = 'Open', Openings__c = 1, Hiring_Manager__c = UserInfo.getUserId());
        insert req;

        update new Job_Requisition__c(Id = req.Id, Hiring_Manager__c = hm.Id);
        Test.getEventBus().deliver();

        System.assertEquals(hm.Id, [SELECT Hiring_Manager__c FROM Job_Requisition__c WHERE Id = :req.Id].Hiring_Manager__c);
    }
}