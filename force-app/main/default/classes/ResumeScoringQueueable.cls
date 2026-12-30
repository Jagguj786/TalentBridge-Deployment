public with sharing class ResumeScoringQueueable implements Queueable, Database.AllowsCallouts {

    private Set<Id> candidateIds;

    public ResumeScoringQueueable(Set<Id> candidateIds) {
        this.candidateIds = candidateIds;
    }

    public void execute(QueueableContext ctx) {
        System.debug(LoggingLevel.INFO, '[ResumeScoringQueueable] Started. Job: ' + ctx.getJobId()
            + ', candidates: ' + candidateIds.size());

        List<Candidate__c> candidates = [
            SELECT Id, Resume_Score__c FROM Candidate__c
            WHERE Id IN :candidateIds
            WITH USER_MODE
        ];
        System.debug(LoggingLevel.INFO, '[ResumeScoringQueueable] Candidates found: ' + candidates.size());

        for (Candidate__c c : candidates) {
            c.Resume_Score__c = ResumeScoringService.scoreResume(c.Id);
        }

        if (!candidates.isEmpty() && Schema.sObjectType.Candidate__c.isUpdateable()) {
            update candidates;
            System.debug(LoggingLevel.INFO, '[ResumeScoringQueueable] Updated ' + candidates.size() + ' candidates');
        } else {
            System.debug(LoggingLevel.WARN, '[ResumeScoringQueueable] Nothing updated (no records or no update access)');
        }
    }
}