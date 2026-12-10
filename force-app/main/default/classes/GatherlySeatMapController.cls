/**
 * Seat map for internal record pages: a Venue shows its layout, an Event shows who sits where.
 * Who calls it: the gatherlyEventSeatMap component on the Venue and Event record pages (getSeatMap), which draws it with the
 * gatherlySeatMap component. It returns a GatherlyEventView; for an event it also fills seatOwners (seat -> reference and name).
 */
public with sharing class GatherlySeatMapController {
    @AuraEnabled(cacheable=false)
    public static GatherlyEventView getSeatMap(Id recordId) {
        if (recordId.getSObjectType() == Venue__c.SObjectType) {
            Venue__c v = [SELECT Id, Name, City__c, Address__c, Rows__c, Seats_Per_Row__c FROM Venue__c WHERE Id = :recordId];
            Product2 preview = new Product2(Name = v.Name, Special_Requests__c = false);
            preview.Venue__r = v;
            GatherlyEventView view = new GatherlyEventView(preview);
            view.rows = v.Rows__c.intValue();
            view.seatsPerRow = v.Seats_Per_Row__c.intValue();
            view.capacity = view.rows * view.seatsPerRow;
            view.takenSeats = new List<String>();
            view.vipSeats = new List<String>();
            return view;
        }
        Product2 e = GatherlyService.getEvent(recordId);
        GatherlyEventView view = new GatherlyEventView(e).withSeatMap(e);
        view.seatOwners = new Map<String, String>();
        for (Booked_Seat__c s : [
            SELECT Seat_Label__c, Opportunity__r.Reference__c, Opportunity__r.Guest_First_Name__c, Opportunity__r.Guest_Last_Name__c
            FROM Booked_Seat__c
            WHERE Event__c = :recordId
        ]) {
            view.seatOwners.put(
                s.Seat_Label__c,
                s.Opportunity__r.Reference__c + ' · ' +
                (s.Opportunity__r.Guest_First_Name__c == null ? '' : s.Opportunity__r.Guest_First_Name__c + ' ') +
                s.Opportunity__r.Guest_Last_Name__c
            );
        }
        return view;
    }
}
