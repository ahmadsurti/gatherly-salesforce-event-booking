/** Seat map for internal record pages: a Venue shows its layout, an Event shows who sits where. */
public with sharing class GatherlySeatMapController {
    @AuraEnabled(cacheable=false)
    public static GatherlyEventView getSeatMap(Id recordId) {
        if (recordId.getSObjectType() == Venue__c.SObjectType) {
            Venue__c v = [SELECT Id, Name, City__c, Address__c, Rows__c, Seats_Per_Row__c FROM Venue__c WHERE Id = :recordId];
            Gatherly_Event__c preview = new Gatherly_Event__c(Name = v.Name, Special_Requests__c = false);
            preview.Venue__r = v;
            GatherlyEventView view = new GatherlyEventView(preview);
            view.rows = v.Rows__c.intValue();
            view.seatsPerRow = v.Seats_Per_Row__c.intValue();
            view.capacity = view.rows * view.seatsPerRow;
            view.takenSeats = new List<String>();
            view.vipSeats = new List<String>();
            return view;
        }
        Gatherly_Event__c e = GatherlyService.getEvent(recordId);
        GatherlyEventView view = new GatherlyEventView(e).withSeatMap(e);
        view.seatOwners = new Map<String, String>();
        for (Booked_Seat__c s : [
            SELECT Seat_Label__c, Registration__r.Name, Registration__r.Guest_First_Name__c, Registration__r.Guest_Last_Name__c
            FROM Booked_Seat__c
            WHERE Registration__r.Event__c = :recordId
        ]) {
            view.seatOwners.put(
                s.Seat_Label__c,
                s.Registration__r.Name + ' · ' +
                (s.Registration__r.Guest_First_Name__c == null ? '' : s.Registration__r.Guest_First_Name__c + ' ') +
                s.Registration__r.Guest_Last_Name__c
            );
        }
        return view;
    }
}
