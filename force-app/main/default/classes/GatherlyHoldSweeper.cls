/**
 * Hourly safety net: gives back seats from holds that ran out and expires lapsed approvals. Availability is also checked
 * every time someone looks at an event, so seats are never wrongly blocked; this just keeps the dashboard numbers tidy.
 * Schedule once:  System.schedule('Gatherly hold sweeper', '0 0 * * * ?', new GatherlyHoldSweeper());
 */
public without sharing class GatherlyHoldSweeper implements Schedulable {
    public void execute(SchedulableContext ctx) {
        GatherlyCheckout.releaseExpired(null);
    }
}
