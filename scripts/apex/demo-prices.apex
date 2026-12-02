// Sample ticket prices so the payment flow has something to charge (0 = free).
//   sf apex run -o practice -f scripts/apex/demo-prices.apex
Map<String, List<Decimal>> prices = new Map<String, List<Decimal>>{
    'TechSummit 2026' => new List<Decimal>{ 499, 0 },
    'GenAI Builders Meetup' => new List<Decimal>{ 299, 0 },
    'Founders\' Dinner: Bootstrapped to Series A' => new List<Decimal>{ 1500, 3000 }
};
List<Product2> evs = [SELECT Id, Name FROM Product2 WHERE Name IN :prices.keySet()];
for (Product2 p : evs) {
    p.Ticket_Price__c = prices.get(p.Name)[0];
    p.VIP_Price__c = prices.get(p.Name)[1];
}
update evs;

// The one VIP approval made before payments existed (it already has its seat): count it as a confirmed VIP booking.
// This sends that guest the confirmation email.
List<Opportunity> legacy = [SELECT Id FROM Opportunity WHERE StageName = 'Approved' AND Seat_Labels__c != NULL AND Pay_Token__c = NULL];
for (Opportunity o : legacy) {
    o.StageName = 'Confirmed';
    o.Is_VIP__c = true;
}
update legacy;
System.debug('DONE priced=' + evs.size() + ' legacy=' + legacy.size());
