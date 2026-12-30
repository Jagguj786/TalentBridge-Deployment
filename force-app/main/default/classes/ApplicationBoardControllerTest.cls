@isTest
private class ApplicationBoardControllerTest {

    private static Job_Requisition__c makeReq(String title) {
        Job_Requisition__c r = new Job_Requisition__c(
            Title__c = title, Status__c = 'Open', Openings__c = 1,
            Hiring_Manager__c = UserInfo.getUserId());
        insert r;
        return r;
    }

    private static Job_Application__c makeApp(Job_Requisition__c r, String lastName, String status) {
        Candidate__c c = new Candidate__c(
            Last_Name__c = lastName, First_Name__c = 'Test',
            Email__c = lastName.toLowerCase() + '@example.com');
        insert c;
        Job_Application__c a = new Job_Application__c(
            Candidate__c = c.Id, Job_Requisition__c = r.Id,
            Status__c = status, Applied_Date__c = Date.today());
        if (status == 'Rejected') {
            a.Rejection_Reason__c = 'Not a Fit';
        }
        insert a;
        return a;
    }

    @isTest
    static void testOnlyOpenApplicationsAreReturned() {
        JobApplicationService.skipScoring = true;
        Job_Requisition__c r = makeReq('Board Req');
        makeApp(r, 'Newbie', 'New');
        makeApp(r, 'Screened', 'Screening');
        makeApp(r, 'Hiredperson', 'Hired');
        makeApp(r, 'Rejectedperson', 'Rejected');

        List<Job_Application__c> rows = ApplicationBoardController.getOpenApplications('');

        System.assertEquals(2, rows.size(), 'Hired and Rejected must be excluded');
    }

    @isTest
    static void testSearchFiltersByCandidateName() {
        JobApplicationService.skipScoring = true;
        Job_Requisition__c r = makeReq('Search Req');
        makeApp(r, 'Alphabet', 'New');
        makeApp(r, 'Bravo', 'New');

        List<Job_Application__c> rows = ApplicationBoardController.getOpenApplications('alph');

        System.assertEquals(1, rows.size());
        System.assertEquals('Alphabet', rows[0].Candidate__r.Last_Name__c);
    }

    @isTest
    static void testUpdateStatusSucceeds() {
        JobApplicationService.skipScoring = true;
        Job_Application__c a = makeApp(makeReq('Update Req'), 'Mover', 'Screening');

        Test.startTest();
        ApplicationBoardController.updateApplicationStatus(a.Id, 'Interviewing', null);
        Test.stopTest();

        System.assertEquals('Interviewing',
            [SELECT Status__c FROM Job_Application__c WHERE Id = :a.Id].Status__c);
    }

    @isTest
    static void testRejectWithoutReasonIsBlocked() {
        JobApplicationService.skipScoring = true;
        Job_Application__c a = makeApp(makeReq('Reject Req'), 'Noreason', 'Screening');

        try {
            ApplicationBoardController.updateApplicationStatus(a.Id, 'Rejected', null);
            System.assert(false, 'Expected the validation rule to block this update');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().containsIgnoreCase('rejection reason'),
                'Unexpected message: ' + e.getMessage());
        }
        System.assertEquals('Screening',
            [SELECT Status__c FROM Job_Application__c WHERE Id = :a.Id].Status__c);
    }

    @isTest
    static void testRejectWithReasonCancelsPendingInterviews() {
        JobApplicationService.skipScoring = true;
        Job_Application__c a = makeApp(makeReq('Cascade Req'), 'Cascade', 'Interviewing');
        Interview__c iv = new Interview__c(
            Job_Application__c = a.Id, Interviewer__c = UserInfo.getUserId(),
            Scheduled__c = Datetime.now().addDays(1), Interview_Type__c = 'Technical');
        insert iv;

        Test.startTest();
        ApplicationBoardController.updateApplicationStatus(a.Id, 'Rejected', 'Not a Fit');
        Test.stopTest();

        System.assertEquals('Rejected',
            [SELECT Status__c FROM Job_Application__c WHERE Id = :a.Id].Status__c);
        System.assertEquals('Fail',
            [SELECT Outcome__c FROM Interview__c WHERE Id = :iv.Id].Outcome__c,
            'The Phase 6 trigger should cancel pending interviews');
    }

    @isTest
    static void testBlankInputThrows() {
        try {
            ApplicationBoardController.updateApplicationStatus(null, '', null);
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().containsIgnoreCase('required'));
        }
    }
}