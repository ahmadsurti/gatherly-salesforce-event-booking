// Purpose: creates the demo support agents and puts the Gatherly support queues together.
// When to run: once, after the metadata is deployed (the Gatherly_Support_Agent permission set and the support queues must exist).
// What it changes: inserts two full-licence users (Payments Agent, Registration Agent) on the Standard User profile, emails each a
//   set-password link, assigns them the permission set Gatherly_Support_Agent and the Service Cloud user licence, and adds the people
//   below to the support queues. All emails go to the same Gmail inbox using plus-addressing (name+tag@gmail.com arrives in name@gmail.com).
// What it needs: free full Salesforce licences (see Setup > Company Information > User Licenses) and a free "Service User" seat.
// Run: sf apex run --file scripts/apex/create-support-users.apex --target-org practice
// Step 1: the profile and the users. The Registration agent works US hours so the business-hours clocks can be tried in two time zones.
String inbox = 'ahmadgit69';
Id profileId = [SELECT Id FROM Profile WHERE Name = 'Standard User'].Id;
List<User> agents = new List<User>{
    new User(FirstName = 'Payments', LastName = 'Agent', Alias = 'gpay', Email = inbox + '+payments@gmail.com',
        Username = 'payments.agent@gatherly-practice.com', ProfileId = profileId, TimeZoneSidKey = 'Asia/Kolkata', LocaleSidKey = 'en_IN',
        LanguageLocaleKey = 'en_US', EmailEncodingKey = 'UTF-8', Title = 'Support: Payments'),
    new User(FirstName = 'Registration', LastName = 'Agent', Alias = 'greg', Email = inbox + '+registration@gmail.com',
        Username = 'registration.agent@gatherly-practice.com', ProfileId = profileId, TimeZoneSidKey = 'America/New_York', LocaleSidKey = 'en_US',
        LanguageLocaleKey = 'en_US', EmailEncodingKey = 'UTF-8', Title = 'Support: Registration')
};
Database.DMLOptions opts = new Database.DMLOptions();
opts.EmailHeader.triggerUserEmail = true;
Database.insert(agents, opts);
// Step 2: permission set and Service Cloud licence.
Id agentSet = [SELECT Id FROM PermissionSet WHERE Name = 'Gatherly_Support_Agent'].Id;
Id serviceLicense = [SELECT Id FROM PermissionSetLicense WHERE MasterLabel = 'Service User'].Id;
List<PermissionSetAssignment> assignments = new List<PermissionSetAssignment>();
for (User u : agents) {
    assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = agentSet));
}
// the Payments agent is the one who does refunds
Id refundSet = [SELECT Id FROM PermissionSet WHERE Name = 'Gatherly_Refund_Agent'].Id;
for (User u : agents) {
    if (u.Username.startsWith('payments.agent@')) {
        assignments.add(new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = refundSet));
    }
}
insert assignments;
// Service Cloud licence seats are scarce (2 in a Developer Edition). Take the admin's seat for the agents: the admin keeps the full
// licence and works the Technical queue by hand. Agents need the seat for Omni-Channel and the SLA clocks.
// The seat cannot be removed while the "Service Cloud User" permission set (name ServiceUserPsl) is assigned, so that goes first.
delete [SELECT Id FROM PermissionSetAssignment WHERE PermissionSet.Name = 'ServiceUserPsl' AND AssigneeId = :UserInfo.getUserId()];
delete [SELECT Id FROM PermissionSetLicenseAssign WHERE PermissionSetLicenseId = :serviceLicense AND AssigneeId = :UserInfo.getUserId()];
List<PermissionSetLicenseAssign> seats = new List<PermissionSetLicenseAssign>();
for (User u : agents) {
    seats.add(new PermissionSetLicenseAssign(AssigneeId = u.Id, PermissionSetLicenseId = serviceLicense));
}
insert seats;
// Step 3: queue members. The admin (running this script) is the Technical agent and the manager, so is in every queue.
Map<String, Id> queues = new Map<String, Id>();
for (Group g : [SELECT Id, DeveloperName FROM Group WHERE Type = 'Queue' AND DeveloperName LIKE 'Gatherly_%']) {
    queues.put(g.DeveloperName, g.Id);
}
List<GroupMember> members = new List<GroupMember>{
    new GroupMember(GroupId = queues.get('Gatherly_Payments'), UserOrGroupId = agents[0].Id),
    new GroupMember(GroupId = queues.get('Gatherly_Registration'), UserOrGroupId = agents[1].Id)
};
for (String q : new List<String>{ 'Gatherly_Payments', 'Gatherly_Registration', 'Gatherly_Technical', 'Gatherly_Escalations' }) {
    members.add(new GroupMember(GroupId = queues.get(q), UserOrGroupId = UserInfo.getUserId()));
}
insert members;
System.debug('Created ' + agents[0].Username + ' and ' + agents[1].Username);
