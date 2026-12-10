// Purpose: creates the two internal users who work in the Lightning apps: an Event Organizer and an Event Approver.
// When to run: once, when setting up a new org. Running it again fails because the usernames already exist.
// What it changes: inserts two User records (Organizer on the Standard User profile, Approver on Standard Platform User),
//   emails each a "set your password" link, and assigns the permission sets Gatherly_Organizer and Gatherly_Approver.
// What it needs: the metadata already deployed (the two permission sets must exist). Edit the email addresses and usernames below first;
//   usernames must be unique across all Salesforce orgs.
// Run: sf apex run --file scripts/apex/create-users.apex --target-org practice
// Step 1: look up the two profiles by name.
Map<String, Id> profiles = new Map<String, Id>();
for (Profile p : [SELECT Id, Name FROM Profile WHERE Name IN ('Standard User', 'Standard Platform User')]) {
    profiles.put(p.Name, p.Id);
}
// Step 2: build the two users (Organizer first, Approver second; the permission set step below relies on this order).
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
// Step 3: insert them with the option that sends each the welcome email.
Database.DMLOptions opts = new Database.DMLOptions();
opts.EmailHeader.triggerUserEmail = true; // sends the welcome / set-password email
Database.insert(users, opts);

// Step 4: give each user the permission set for their role.
Map<String, Id> sets = new Map<String, Id>();
for (PermissionSet ps : [SELECT Id, Name FROM PermissionSet WHERE Name IN ('Gatherly_Organizer', 'Gatherly_Approver')]) {
    sets.put(ps.Name, ps.Id);
}
insert new List<PermissionSetAssignment>{
    new PermissionSetAssignment(AssigneeId = users[0].Id, PermissionSetId = sets.get('Gatherly_Organizer')),
    new PermissionSetAssignment(AssigneeId = users[1].Id, PermissionSetId = sets.get('Gatherly_Approver'))
};
System.debug('Created ' + users[0].Username + ' and ' + users[1].Username);
