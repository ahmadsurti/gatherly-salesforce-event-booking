// The hold sweeper runs every 15 minutes (Salesforce has no every-15-minutes cron, so it is four jobs: :00, :15, :30, :45).
// Apex deploys are blocked while a scheduled job of a class in the deploy is pending, so abort the jobs before deploying Apex and schedule them again after:
//   abort:    for (CronTrigger c : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name LIKE 'Gatherly hold sweeper%']) { System.abortJob(c.Id); }
//   schedule: sf apex run -o practice -f scripts/apex/schedule-hold-sweeper.apex
Map<String, String> jobs = new Map<String, String>{
    'Gatherly hold sweeper' => '0 0 * * * ?',
    'Gatherly hold sweeper :15' => '0 15 * * * ?',
    'Gatherly hold sweeper :30' => '0 30 * * * ?',
    'Gatherly hold sweeper :45' => '0 45 * * * ?'
};
for (String name : jobs.keySet()) {
    if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :name] == 0) {
        System.schedule(name, jobs.get(name), new GatherlyHoldSweeper());
    }
}
