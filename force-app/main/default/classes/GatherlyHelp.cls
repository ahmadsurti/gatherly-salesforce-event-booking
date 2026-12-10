/**
 * The website Help page: reads Knowledge articles for guests. A guest has no record access of their own, so the site calls this class
 * (through GatherlySiteController) and never reads Knowledge itself. The queries say WITH SYSTEM_MODE: without it a guest sees no article
 * (and cannot even name some Knowledge fields), because Knowledge checks the running user.
 *
 * Only an article that is Published AND ticked "Show On Website" is shown, so staff can keep internal articles (for example, how to do a
 * refund) that agents see in the console but guests never do. The list carries no text; the text of one article is fetched when the
 * guest opens it. The answer is rich text, which Salesforce cleans of scripts when it is saved in Knowledge.
 */
public without sharing class GatherlyHelp {
    public class Article {
        @AuraEnabled
        public String urlName;
        @AuraEnabled
        public String title;
        @AuraEnabled
        public String summary;
        @AuraEnabled
        public String topic;
        @AuraEnabled
        public String answer;
    }

    /** Every article guests may read, grouped by topic and then by title. No article text. */
    public static List<Article> articles() {
        List<Article> out = new List<Article>();
        List<Knowledge__kav> rows = [
            SELECT UrlName, Title, Summary, Topic__c
            FROM Knowledge__kav
            WHERE PublishStatus = 'Online' AND Language = 'en_US' AND Show_On_Website__c = true
            WITH SYSTEM_MODE
            ORDER BY Topic__c, Title
            LIMIT 200
        ];
        for (Knowledge__kav k : rows) {
            out.add(toArticle(k, false));
        }
        return out;
    }

    /** One article with its text, or null when there is no such article for guests (unknown, draft, archived or internal). */
    public static Article article(String urlName) {
        if (String.isBlank(urlName)) {
            return null;
        }
        List<Knowledge__kav> rows = [
            SELECT UrlName, Title, Summary, Topic__c, Answer__c
            FROM Knowledge__kav
            WHERE PublishStatus = 'Online' AND Language = 'en_US' AND Show_On_Website__c = true AND UrlName = :urlName
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        return rows.isEmpty() ? null : toArticle(rows[0], true);
    }

    private static Article toArticle(Knowledge__kav k, Boolean withText) {
        Article a = new Article();
        a.urlName = k.UrlName;
        a.title = k.Title;
        a.summary = k.Summary;
        a.topic = k.Topic__c;
        a.answer = withText ? k.Answer__c : null;
        return a;
    }
}
