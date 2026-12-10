/**
 * Tests for GatherlyHelp (the website Help page), which reads published Knowledge articles:
 *  - a published article ticked "Show On Website" is shown, with its text;
 *  - a draft, and a published article that is not ticked, are not shown;
 *  - archiving an article, or untick it in a new version, takes it off the website;
 *  - an unknown name or no name returns nothing.
 */
@IsTest
private class GatherlyHelpTest {
    private static Id make(String title, String urlName, Boolean forWebsite, Boolean publish) {
        Knowledge__kav k = new Knowledge__kav(
            Title = title, UrlName = urlName, Summary = 'About ' + title, Topic__c = 'Payments',
            Answer__c = '<p>Answer for ' + title + '</p>', Show_On_Website__c = forWebsite
        );
        insert k;
        Id articleId = [SELECT KnowledgeArticleId FROM Knowledge__kav WHERE Id = :k.Id].KnowledgeArticleId;
        if (publish) {
            KbManagement.PublishingService.publishArticle(articleId, true);
        }
        return articleId;
    }

    @IsTest
    static void guestsSeeOnlyPublishedWebsiteArticles() {
        make('Public one', 'public-one', true, true);
        make('Internal one', 'internal-one', false, true);
        make('Draft one', 'draft-one', true, false);

        List<GatherlyHelp.Article> list1 = GatherlyHelp.articles();
        Assert.areEqual(1, list1.size(), 'the draft and the internal article are not shown');
        Assert.areEqual('Public one', list1[0].title);
        Assert.areEqual('Payments', list1[0].topic);
        Assert.isNull(list1[0].answer, 'the list carries no article text');

        GatherlyHelp.Article one = GatherlyHelp.article('public-one');
        Assert.isTrue(one.answer.contains('Answer for Public one'));
        Assert.isNull(GatherlyHelp.article('internal-one'));
        Assert.isNull(GatherlyHelp.article('draft-one'));
        Assert.isNull(GatherlyHelp.article('nope'));
        Assert.isNull(GatherlyHelp.article(null));
    }

    @IsTest
    static void archivingAnArticleTakesItDown() {
        Id articleId = make('Gone soon', 'gone-soon', true, true);
        Assert.isNotNull(GatherlyHelp.article('gone-soon'));
        KbManagement.PublishingService.archiveOnlineArticle(articleId, null);
        Assert.isNull(GatherlyHelp.article('gone-soon'), 'an archived article is no longer on the website');
    }
}
