/**
 * Safety net, run every 15 minutes: gives back seats from holds that ran out, expires lapsed approvals and offers freed seats to
 * the waitlist. Availability is also checked every time someone looks at an event, so seats are never wrongly blocked; this just
 * keeps the dashboard numbers tidy.
 * Schedule once (Salesforce has no every-15-minutes cron, so four jobs):
 *   System.schedule('Gatherly hold sweeper', '0 0 * * * ?', new GatherlyHoldSweeper());
 * and the same at '0 15 * * * ?', '0 30 * * * ?', '0 45 * * * ?' under the names 'Gatherly hold sweeper :15', ':30' and ':45'.
 * scripts/apex/schedule-hold-sweeper.apex does this, and holds the line that aborts the jobs before a deploy of these classes.
 * It only calls GatherlyCheckout.releaseExpired(null) and GatherlyWaitlist.offer(null); the rules are in those two classes.
 */
public without sharing class GatherlyHoldSweeper implements Schedulable {
    public void execute(SchedulableContext ctx) {
        GatherlyCheckout.releaseExpired(null);
        GatherlyWaitlist.offer(null); // lapsed holds and approvals free seats: offer them to the next people in line
    }
}
