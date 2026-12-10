// Purpose: schedules GatherlyHoldSweeper, which frees seats from holds and approvals that have run out and then offers the freed seats to the waitlist.
// When to run: once on a new org, and again after every Apex deploy (see below). It is safe to re-run: a job whose name already exists is skipped.
// What it changes: creates four scheduled jobs (CronTrigger records) named 'Gatherly hold sweeper', and the same name with ':15', ':30' and ':45' added.
// The hold sweeper runs every 15 minutes (Salesforce has no every-15-minutes cron, so it is four jobs: :00, :15, :30, :45).
// Apex deploys are blocked while a scheduled job of a class in the deploy is pending, so abort the jobs before deploying Apex and schedule them again after:
//   abort:    for (CronTrigger c : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name LIKE 'Gatherly hold sweeper%']) { System.abortJob(c.Id); }
//   schedule: sf apex run -o practice -f scripts/apex/schedule-hold-sweeper.apex
// Job name => cron expression (seconds, minutes, hours, day of month, month, day of week, with ? meaning any day of week). Each runs at its minute of every hour.
Map<String, String> jobs = new Map<String, String>{
    'Gatherly hold sweeper' => '0 0 * * * ?',
    'Gatherly hold sweeper :15' => '0 15 * * * ?',
    'Gatherly hold sweeper :30' => '0 30 * * * ?',
    'Gatherly hold sweeper :45' => '0 45 * * * ?'
};
// Schedule each job only if no job with that name exists yet.
for (String name : jobs.keySet()) {
    if ([SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :name] == 0) {
        System.schedule(name, jobs.get(name), new GatherlyHoldSweeper());
    }
}
