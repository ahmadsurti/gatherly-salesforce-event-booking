/**
 * Public (guest, no login) API for the Gatherly site.
 * Only exposes published, upcoming events and the three guest actions. Guests never get record
 * access of their own; all rules live in GatherlyService.
 */
public without sharing class GatherlySiteController {
    @AuraEnabled
    public static List<GatherlyEventView> getEvents() {
        List<GatherlyEventView> out = new List<GatherlyEventView>();
        for (Gatherly_Event__c e : [
            SELECT Id, Name, Status__c, Type_Name__c, Start__c, End__c, Description__c, Image_URL__c, Image_URLs__c, Tagline__c,
                Special_Requests__c, Reserved_VIP_Seats__c, Capacity__c, Public_Seats_Left__c, VIP_Seats_Left__c,
                Seats_Booked__c, VIP_Seats_Given__c, Venue__r.Name, Venue__r.City__c, Venue__r.Address__c
            FROM Gatherly_Event__c
            WHERE Status__c = 'Published' AND Start__c > :System.now()
            WITH SYSTEM_MODE ORDER BY Start__c
            LIMIT 100
        ]) {
            out.add(new GatherlyEventView(e));
        }
        GatherlyCardData.fill(out);
        return out;
    }

    @AuraEnabled
    public static GatherlyEventView getEvent(Id eventId) {
        try {
            Gatherly_Event__c e = GatherlyService.getEvent(eventId);
            if (e.Status__c != 'Published') {
                throw new GatherlyService.GatherlyException('This event is not available.');
            }
            GatherlyEventView view = new GatherlyEventView(e).withSeatMap(e);
            GatherlyCardData.fill(new List<GatherlyEventView>{ view });
            return view;
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyService.Result book(Id eventId, GatherlyService.Guest guest, List<String> seats) {
        try {
            return GatherlyService.bookSeats(eventId, guest, seats);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyService.Result requestVip(Id eventId, GatherlyService.Guest guest, Integer seats, String note) {
        try {
            return GatherlyService.requestVip(eventId, guest, seats, note);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyService.Result joinInterested(Id eventId, GatherlyService.Guest guest, Integer seats) {
        try {
            return GatherlyService.joinInterested(eventId, guest, seats);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    public static AuraHandledException toAura(Exception ex) {
        String msg = ex instanceof GatherlyService.GatherlyException
            ? ex.getMessage()
            : 'Something went wrong. Please try again.';
        if (!(ex instanceof GatherlyService.GatherlyException)) {
            System.debug(LoggingLevel.ERROR, ex.getMessage() + '\n' + ex.getStackTraceString());
        }
        AuraHandledException aura = new AuraHandledException(msg);
        aura.setMessage(msg);
        return aura;
    }
}
