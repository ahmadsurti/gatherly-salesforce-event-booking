/**
 * Tests for GatherlyOmni, the skill based Omni-Channel routing of new support cases.
 * Scenarios: a new case is handed to Omni-Channel with its Topic skill required and its Region skill preferred; a case for a country
 * with no Region skill still gets its Topic skill; a closed case is not routed; the skill names are built the way the metadata names them.
 */
@IsTest
private class GatherlyOmniTest {
    static List<SkillRequirement> needs(Id caseId) {
        return [
            SELECT IsAdditionalSkill, Skill.DeveloperName FROM SkillRequirement
            WHERE RelatedRecordId IN (SELECT Id FROM PendingServiceRouting WHERE WorkItemId = :caseId)
            ORDER BY Skill.DeveloperName
        ];
    }

    @IsTest
    static void aNewCaseRequiresTheTopicSkillAndPrefersTheRegionSkill() {
        Case c = new Case(Subject = 'Refund please', SuppliedEmail = 'a@example.com', Origin = 'Email', Region__c = 'India', Priority = 'High');
        GatherlyCases.insertRouted(new List<Case>{ c });
        PendingServiceRouting p = [SELECT IsReadyForRouting, RoutingType, RoutingPriority FROM PendingServiceRouting WHERE WorkItemId = :c.Id];
        Assert.isTrue(p.IsReadyForRouting, 'routing error: ' + GatherlyOmni.lastError);
        Assert.areEqual('SkillsBased', p.RoutingType);
        Assert.areEqual(1, p.RoutingPriority, 'high priority is offered first');
        List<SkillRequirement> n = needs(c.Id);
        Assert.areEqual(2, n.size());
        Assert.areEqual('Region_India', n[0].Skill.DeveloperName);
        Assert.isTrue(n[0].IsAdditionalSkill, 'the region is only preferred');
        Assert.areEqual('Topic_Payments', n[1].Skill.DeveloperName);
        Assert.isFalse(n[1].IsAdditionalSkill, 'the topic is required');
    }

    @IsTest
    static void aCountryWithoutARegionSkillStillGetsItsTopicSkill() {
        Case c = new Case(Subject = 'The page is blank', SuppliedEmail = 'b@example.com', Origin = 'Email', Region__c = 'Narnia');
        GatherlyCases.insertRouted(new List<Case>{ c });
        List<SkillRequirement> n = needs(c.Id);
        Assert.areEqual(1, n.size());
        Assert.areEqual('Topic_Technical', n[0].Skill.DeveloperName);
    }

    @IsTest
    static void aClosedCaseIsNotRouted() {
        Case c = new Case(Subject = 'Refund', SuppliedEmail = 'c@example.com', Origin = 'Email', Status = 'Closed');
        insert c;
        Assert.areEqual(0, [SELECT COUNT() FROM PendingServiceRouting WHERE WorkItemId = :c.Id]);
    }

    @IsTest
    static void skillNamesFollowTheMetadataNames() {
        Assert.areEqual('Topic_Payments', GatherlyOmni.topicSkill('Payments'));
        Assert.areEqual('Region_United_States', GatherlyOmni.regionSkill('United States'));
        Assert.isNull(GatherlyOmni.regionSkill(' '));
        Assert.isNull(GatherlyOmni.topicSkill(null));
    }
}
