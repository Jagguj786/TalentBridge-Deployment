public with sharing class ResumeScoringService {

    public static Decimal scoreResume(Id candidateId) {
        System.debug(LoggingLevel.INFO, '[ResumeScoringService] Scoring candidate: ' + candidateId);

        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:Resume_Scoring_Vendor');
        req.setMethod('GET');
        req.setTimeout(10000);

        HttpResponse res = new Http().send(req);
        System.debug(LoggingLevel.INFO, '[ResumeScoringService] Status: ' + res.getStatusCode());
        System.debug(LoggingLevel.DEBUG, '[ResumeScoringService] Body: ' + res.getBody());

        if (res.getStatusCode() == 200) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            Object scoreValue = body.get('score');
            if (scoreValue == null) {
                System.debug(LoggingLevel.WARN, '[ResumeScoringService] No "score" key in response');
                return null;
            }
            Decimal score = Decimal.valueOf(String.valueOf(scoreValue));
            System.debug(LoggingLevel.INFO, '[ResumeScoringService] Parsed score: ' + score);
            return score;
        }

        System.debug(LoggingLevel.ERROR, '[ResumeScoringService] Callout failed, status ' + res.getStatusCode());
        return null;
    }
}