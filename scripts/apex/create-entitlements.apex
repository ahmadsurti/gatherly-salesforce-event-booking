// Creates the two support entitlements every case is given (see GatherlyCases.setSupportLevel): "Standard Support" and "VIP Support",
// on an internal account named "Gatherly Support". Each points at its entitlement process (the deadlines). Safe to run again.
// Run after the entitlement processes are deployed: sf apex run -o practice -f scripts/apex/create-entitlements.apex
Account home;
for (Account a : [SELECT Id FROM Account WHERE Name = 'Gatherly Support' LIMIT 1]) {
    home = a;
}
if (home == null) {
    home = new Account(Name = 'Gatherly Support', Description = 'Internal account that owns the support entitlements. Not a customer.');
    insert home;
}
Map<String, String> plan = new Map<String, String>{ 'Standard Support' => 'Gatherly_Standard_Support_v1', 'VIP Support' => 'Gatherly_VIP_Support_v1' };
Set<String> have = new Set<String>();
for (Entitlement e : [SELECT Name FROM Entitlement WHERE AccountId = :home.Id]) {
    have.add(e.Name);
}
List<Entitlement> fresh = new List<Entitlement>();
for (String name : plan.keySet()) {
    if (have.contains(name)) {
        continue;
    }
    SlaProcess p = [SELECT Id FROM SlaProcess WHERE Name = :plan.get(name) AND IsActive = TRUE LIMIT 1];
    fresh.add(new Entitlement(Name = name, AccountId = home.Id, SlaProcessId = p.Id, StartDate = Date.today().addDays(-1), Type = 'Web Support'));
}
insert fresh;
System.debug('Entitlements created: ' + fresh.size());
