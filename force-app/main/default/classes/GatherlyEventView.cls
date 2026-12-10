/**
 * Plain data sent to the Gatherly components (the public site and the seat map). One object per event, built from a Product2.
 *
 * Who calls it: GatherlySiteController (getEvents, getEvent, pulse) and GatherlySeatMapController build it. GatherlyCardData.fill adds
 * the speakers, the attendee count and the event type artwork. The gatherlySite and gatherlyEventSeatMap components
 * read it. The seat map fields are filled only by withSeatMap (event detail), not in the list.
 */
public without sharing class GatherlyEventView {
    @AuraEnabled
    public Id id;
    @AuraEnabled
    public String name;
    @AuraEnabled
    public String eventType;
    @AuraEnabled
    public String status;
    @AuraEnabled
    public Datetime startsAt;
    @AuraEnabled
    public Datetime endsAt;
    @AuraEnabled
    public String description;
    @AuraEnabled
    public List<String> imageUrls = new List<String>(); // every picture, newest first
    @AuraEnabled
    public String tagline;
    @AuraEnabled
    public String typeCatch; // "Build. Ship. Learn." from the Event Type record
    @AuraEnabled
    public String typeColor; // Green | Orange | Lime | Ice | Mint
    @AuraEnabled
    public Integer attendees;
    @AuraEnabled
    public List<GatherlyCardData.SpeakerView> speakers;
    @AuraEnabled
    public String venueName;
    @AuraEnabled
    public String city;
    @AuraEnabled
    public String address;
    @AuraEnabled
    public Integer capacity;
    @AuraEnabled
    public Integer publicSeatsLeft;
    @AuraEnabled
    public Integer seatsFilled;
    @AuraEnabled
    public Integer seatsBooked; // paid public seats (what the fill meter shows)
    @AuraEnabled
    public Integer seatsHeld; // public seats held for guests who are paying right now
    @AuraEnabled
    public Integer waitlistSeats; // tickets wanted by people on the waitlist
    @AuraEnabled
    public String vessel; // Vessel | Bottle: the drawing that fills up (from the Event Type)
    @AuraEnabled
    public Boolean specialRequests;
    @AuraEnabled
    public Boolean isFull;
    @AuraEnabled
    public Decimal ticketPrice;
    @AuraEnabled
    public Integer maxSeats = GatherlyService.MAX_SEATS;
    // seat map (detail only)
    @AuraEnabled
    public Integer rows;
    @AuraEnabled
    public Integer seatsPerRow;
    @AuraEnabled
    public List<String> takenSeats;
    @AuraEnabled
    public List<String> vipSeats;
    @AuraEnabled
    public Map<String, String> seatOwners; // internal pages only: seat -> "GTH-00012 · Jane Doe"

    /** Copies what the screens need from the event. A missing number becomes 0, never null. */
    public GatherlyEventView(Product2 e) {
        id = e.Id;
        name = e.Name;
        eventType = e.Type_Name__c;
        status = e.Status__c;
        startsAt = e.Start__c;
        endsAt = e.End__c;
        description = e.Description;
        if (String.isNotBlank(e.Image_URLs__c)) {
            for (String u : e.Image_URLs__c.split('\n')) {
                if (String.isNotBlank(u)) {
                    imageUrls.add(u.trim());
                }
            }
        } else if (String.isNotBlank(e.Image_URL__c)) {
            imageUrls.add(e.Image_URL__c);
        }
        tagline = e.Tagline__c;
        venueName = e.Venue__r.Name;
        city = e.Venue__r.City__c;
        address = e.Venue__r.Address__c;
        capacity = toInt(e.Capacity__c);
        publicSeatsLeft = Math.max(0, toInt(e.Public_Seats_Left__c));
        seatsFilled = toInt(e.Seats_Booked__c) + toInt(e.VIP_Seats_Given__c);
        seatsBooked = toInt(e.Seats_Booked__c);
        seatsHeld = toInt(e.Seats_Held__c);
        waitlistSeats = toInt(e.Interested_Seats__c);
        specialRequests = e.Special_Requests__c;
        ticketPrice = GatherlyPricing.ticketPrice(e);
        isFull = publicSeatsLeft <= 0;
    }

    /** Adds the seat map data: venue size, taken seats (paid or held) and the extra VIP seats given out. Detail pages only. */
    public GatherlyEventView withSeatMap(Product2 e) {
        rows = toInt(e.Venue__r.Rows__c);
        seatsPerRow = toInt(e.Venue__r.Seats_Per_Row__c);
        takenSeats = new List<String>(GatherlyService.takenSeats(e.Id));
        vipSeats = GatherlyService.vipSeats(e);
        return this;
    }

    private static Integer toInt(Decimal d) {
        return d == null ? 0 : d.intValue();
    }
}
