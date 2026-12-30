// ===== EDIT THIS LINE =====
String testerUsername = 'jagadeeshteja786@hiringmanager.com';
// ==========================

User tester = [SELECT Id FROM User WHERE Username = :testerUsername];
Id adminId = UserInfo.getUserId();
String stamp = String.valueOf(System.currentTimeMillis());

// "Mine": the Tester is the Hiring Manager. "Other": you are. "Recruiter": used by scenario 1
Job_Requisition__c reqMine = new Job_Requisition__c(Title__c = 'MT Req Mine', Status__c = 'Open',
    Openings__c = 1, Hiring_Manager__c = tester.Id);
Job_Requisition__c reqOther = new Job_Requisition__c(Title__c = 'MT Req Other', Status__c = 'Open',
    Openings__c = 1, Hiring_Manager__c = adminId);
Job_Requisition__c reqRecruiter = new Job_Requisition__c(Title__c = 'MT Req Recruiter', Status__c = 'Open',
    Openings__c = 1, Hiring_Manager__c = adminId, OwnerId = tester.Id);
insert new List<Job_Requisition__c>{ reqMine, reqOther, reqRecruiter };

Candidate__c candMine = new Candidate__c(First_Name__c = 'MT', Last_Name__c = 'CandMine',
    Email__c = 'mt.mine.' + stamp + '@example.com');
Candidate__c candOther = new Candidate__c(First_Name__c = 'MT', Last_Name__c = 'CandOther',
    Email__c = 'mt.other.' + stamp + '@example.com');
Candidate__c candRecruiter = new Candidate__c(First_Name__c = 'MT', Last_Name__c = 'CandRecruiter',
    Email__c = 'mt.recruiter.' + stamp + '@example.com', OwnerId = tester.Id);
insert new List<Candidate__c>{ candMine, candOther, candRecruiter };

insert new List<Job_Application__c>{
    new Job_Application__c(Candidate__c = candMine.Id, Job_Requisition__c = reqMine.Id, Status__c = 'New'),
    new Job_Application__c(Candidate__c = candOther.Id, Job_Requisition__c = reqOther.Id, Status__c = 'New')
};
System.debug(LoggingLevel.INFO, '[MTSeed] done. Wait 10 seconds, then run the Share Viewer');