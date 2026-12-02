// Iteration 2, payment flow: bring existing data in line with the new stages (run once after deploying the payment flow).
//   sf apex run -o practice -f scripts/apex/migrate-2-payment-stages.apex

// 1. VIP approvals made before payments existed already have their seats, so they count as confirmed VIP bookings.
//    Moving a booking to Confirmed sends the confirmation email, so only sample guests (@example.com) are moved here;
//    anything with a real address is left for a person to decide.
List<Opportunity> legacy = [
    SELECT Id FROM Opportunity
    WHERE StageName = 'Approved' AND Seat_Labels__c != NULL AND Pay_Token__c = NULL AND Guest_Email__c LIKE '%@example.com'
];
for (Opportunity o : legacy) {
    o.StageName = 'Confirmed';
    o.Is_VIP__c = true;
}
update legacy;

// 2. requests waiting for the approver are VIP requests
List<Opportunity> req = [SELECT Id FROM Opportunity WHERE StageName = 'Requested'];
for (Opportunity o : req) {
    o.Is_VIP__c = true;
}
update req;

// 3. hourly safety net that gives back seats from holds that ran out
if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = 'Gatherly hold sweeper'] == 0) {
    System.schedule('Gatherly hold sweeper', '0 0 * * * ?', new GatherlyHoldSweeper());
}
System.debug('DONE legacy=' + legacy.size() + ' requests=' + req.size());
