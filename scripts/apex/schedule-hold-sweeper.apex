// Apex deploys are blocked while a scheduled job of a class in the deploy is pending, so the hourly hold sweeper is aborted before deploying Apex and scheduled again after:
//   abort: for (CronTrigger c : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = 'Gatherly hold sweeper']) { System.abortJob(c.Id); }
//   schedule: sf apex run -o practice -f scripts/apex/schedule-hold-sweeper.apex
if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = 'Gatherly hold sweeper'] == 0) {
    System.schedule('Gatherly hold sweeper', '0 0 * * * ?', new GatherlyHoldSweeper());
}
