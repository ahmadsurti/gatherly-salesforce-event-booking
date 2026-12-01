// Creates the Gatherly Event Organizer and Event Approver users and emails each a "set your password" link.
// Run once: sf apex run --file scripts/apex/create-users.apex --target-org practice
Map<String, Id> profiles = new Map<String, Id>();
for (Profile p : [SELECT Id, Name FROM Profile WHERE Name IN ('Standard User', 'Standard Platform User')]) {
    profiles.put(p.Name, p.Id);
}
List<User> users = new List<User>{
    new User(FirstName = 'Event', LastName = 'Organizer', Alias = 'gorg', Email = 'abdullahsurti42@gmail.com',
        Username = 'abdullahsurti42.organizer@gatherly-practice.com', ProfileId = profiles.get('Standard User'),
        TimeZoneSidKey = 'Asia/Kolkata', LocaleSidKey = 'en_IN', LanguageLocaleKey = 'en_US', EmailEncodingKey = 'UTF-8',
        Title = 'Event Organizer'),
    new User(FirstName = 'Event', LastName = 'Approver', Alias = 'gapp', Email = 'abdullahsurti69@gmail.com',
        Username = 'abdullahsurti69.approver@gatherly-practice.com', ProfileId = profiles.get('Standard Platform User'),
        TimeZoneSidKey = 'Asia/Kolkata', LocaleSidKey = 'en_IN', LanguageLocaleKey = 'en_US', EmailEncodingKey = 'UTF-8',
        Title = 'Event Approver')
};
Database.DMLOptions opts = new Database.DMLOptions();
opts.EmailHeader.triggerUserEmail = true; // sends the welcome / set-password email
Database.insert(users, opts);

Map<String, Id> sets = new Map<String, Id>();
for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name IN ('Gatherly_Organizer', 'Gatherly_Approver')]) {
    sets.put(ps.Name, ps.Id);
}
insert new List<PermissionSetAssignment>{
    new PermissionSetAssignment(AssigneeId = users[0].Id, PermissionSetId = sets.get('Gatherly_Organizer')),
    new PermissionSetAssignment(AssigneeId = users[1].Id, PermissionSetId = sets.get('Gatherly_Approver'))
};
System.debug('Created ' + users[0].Username + ' and ' + users[1].Username);
