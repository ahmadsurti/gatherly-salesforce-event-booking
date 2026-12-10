/**
 * Every Gatherly event is a Product with an entry in the Standard Price Book, so bookings can carry real
 * Opportunity Products. The entry's price is the event's Ticket Price (0 = free).
 * The VIP price is not a price book entry: a VIP booking's Opportunity Product line simply uses it as its unit price
 * (GatherlyService.saveBooking and repriceBooking).
 *
 * Who calls it: GatherlyEventTriggerHandler.afterSave (syncEntries, whenever an event is saved), GatherlyService (price book Id, entry
 * and prices for each booking), GatherlyCheckout (amounts to pay), GatherlyEventView (the price shown on the site).
 */
public without sharing class GatherlyPricing {
    private static Id standardId;

    /** The Standard Price Book Id, found once. Tests cannot query it, so they ask Test.getStandardPricebookId(). */
    public static Id standardPricebookId() {
        if (standardId == null) {
            standardId = Test.isRunningTest()
                ? Test.getStandardPricebookId()
                : [SELECT Id FROM Pricebook2 WHERE IsStandard = TRUE WITH SYSTEM_MODE LIMIT 1].Id;
        }
        return standardId;
    }

    /** Makes sure each event has a price book entry whose price matches its ticket price. */
    public static void syncEntries(List<Product2> events) {
        Map<Id, Product2> byId = new Map<Id, Product2>();
        for (Product2 e : events) {
            if (e.Is_Event__c == true && e.Id != null) {
                byId.put(e.Id, e);
            }
        }
        if (byId.isEmpty()) {
            return;
        }
        List<PricebookEntry> toUpdate = new List<PricebookEntry>();
        Set<Id> has = new Set<Id>();
        for (PricebookEntry pe : [
            SELECT Id, Product2Id, UnitPrice FROM PricebookEntry
            WHERE Pricebook2Id = :standardPricebookId() AND Product2Id IN :byId.keySet() WITH SYSTEM_MODE
        ]) {
            has.add(pe.Product2Id);
            Decimal price = ticketPrice(byId.get(pe.Product2Id));
            if (pe.UnitPrice != price) {
                toUpdate.add(new PricebookEntry(Id = pe.Id, UnitPrice = price));
            }
        }
        List<PricebookEntry> toInsert = new List<PricebookEntry>();
        for (Product2 e : byId.values()) {
            if (!has.contains(e.Id)) {
                toInsert.add(new PricebookEntry(Pricebook2Id = standardPricebookId(), Product2Id = e.Id, UnitPrice = ticketPrice(e), IsActive = true));
            }
        }
        update as system toUpdate;
        insert as system toInsert;
    }

    /** The price book entry for one event (created if it is missing). */
    public static Id entryFor(Product2 e) {
        List<PricebookEntry> pe = [
            SELECT Id FROM PricebookEntry WHERE Pricebook2Id = :standardPricebookId() AND Product2Id = :e.Id WITH SYSTEM_MODE LIMIT 1
        ];
        if (pe.isEmpty()) {
            syncEntries(new List<Product2>{ e });
            return entryFor(e);
        }
        return pe[0].Id;
    }

    /** The ordinary seat price. An event with no price is free (0): GatherlyCheckout books free events without payment. */
    public static Decimal ticketPrice(Product2 e) {
        return e.Ticket_Price__c == null ? 0 : e.Ticket_Price__c;
    }

    public static Decimal vipPrice(Product2 e) {
        return e.VIP_Price__c == null ? 0 : e.VIP_Price__c;
    }

    /** The price of one seat: the VIP price for a VIP booking, otherwise the ticket price. */
    public static Decimal seatPrice(Product2 e, Boolean vip) {
        return vip == true ? vipPrice(e) : ticketPrice(e);
    }
}
