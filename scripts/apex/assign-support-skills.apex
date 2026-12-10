// Makes the two demo support agents routable in Omni-Channel: a Service Resource for each, with the skills of their team and region.
// Payments Agent covers Payments for India; Registration Agent covers Registration for the United States. Run once after the skills
// and the Gatherly Cases service channel are deployed; safe to run again (existing resources and skills are kept).
// sf apex run -o practice -f scripts/apex/assign-support-skills.apex
Map<String, List<String>> plan = new Map<String, List<String>>{
    'payments.agent@gatherly-practice.com' => new List<String>{ 'Topic_Payments', 'Region_India' },
    'registration.agent@gatherly-practice.com' => new List<String>{ 'Topic_Registration', 'Region_United_States' }
};
Map<String, Id> skills = new Map<String, Id>();
for (Skill s : [SELECT Id, DeveloperName FROM Skill]) {
    skills.put(s.DeveloperName, s.Id);
}
Map<String, User> users = new Map<String, User>();
for (User u : [SELECT Id, Name, Username FROM User WHERE Username IN :plan.keySet()]) {
    users.put(u.Username, u);
}
Map<Id, ServiceResource> resources = new Map<Id, ServiceResource>();
for (ServiceResource r : [SELECT Id, RelatedRecordId FROM ServiceResource WHERE RelatedRecordId IN :users.values()]) {
    resources.put(r.RelatedRecordId, r);
}
List<ServiceResource> fresh = new List<ServiceResource>();
for (User u : users.values()) {
    if (!resources.containsKey(u.Id)) {
        fresh.add(new ServiceResource(Name = u.Name, RelatedRecordId = u.Id, ResourceType = 'A', IsActive = true));
    }
}
insert fresh;
for (ServiceResource r : fresh) {
    resources.put(r.RelatedRecordId, r);
}
Set<String> have = new Set<String>();
for (ServiceResourceSkill k : [SELECT ServiceResourceId, SkillId FROM ServiceResourceSkill WHERE ServiceResourceId IN :resources.values()]) {
    have.add(k.ServiceResourceId + '|' + k.SkillId);
}
List<ServiceResourceSkill> add = new List<ServiceResourceSkill>();
for (String username : plan.keySet()) {
    Id resourceId = resources.get(users.get(username).Id).Id;
    for (String skill : plan.get(username)) {
        if (!have.contains(resourceId + '|' + skills.get(skill))) {
            add.add(new ServiceResourceSkill(ServiceResourceId = resourceId, SkillId = skills.get(skill), EffectiveStartDate = System.now().addDays(-1)));
        }
    }
}
insert add;
System.debug('Skills added: ' + add.size());
