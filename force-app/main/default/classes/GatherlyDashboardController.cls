/**
 * Organizer dashboard: how full each event is, how many more people wanted in, and what to do next.
 * Demand = every seat anyone asked for (booked + VIP + pending + rejected + interested).
 *
 * Who calls it: the gatherlyOrganizerDashboard component (getDashboard). It does not count bookings itself: it reads the numbers
 * that GatherlyRollup keeps on each event (Seats_Booked__c, Total_Demand__c and so on) and the formula Overflow_Demand__c. Runs with
 * sharing, so it shows what the signed-in user may see.
 */
public with sharing class GatherlyDashboardController {
    public class EventRow {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String eventType;
        @AuraEnabled
        public String typeColor;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Datetime startsAt;
        @AuraEnabled
        public Boolean isPast;
        @AuraEnabled
        public String venue;
        @AuraEnabled
        public Integer capacity;
        @AuraEnabled
        public Integer booked;
        @AuraEnabled
        public Integer vip;
        @AuraEnabled
        public Integer pending;
        @AuraEnabled
        public Integer interested;
        @AuraEnabled
        public Integer demand;
        @AuraEnabled
        public Integer overflow;
        @AuraEnabled
        public Integer fillPct;
        @AuraEnabled
        public Integer demandPct;
        @AuraEnabled
        public String advice;
        @AuraEnabled
        public String tone; // hot | warm | good | cold | neutral
    }

    public class TypeRow {
        @AuraEnabled
        public String eventType;
        @AuraEnabled
        public String typeColor;
        @AuraEnabled
        public Integer events = 0;
        @AuraEnabled
        public Integer capacity = 0;
        @AuraEnabled
        public Integer filled = 0;
        @AuraEnabled
        public Integer demand = 0;
        @AuraEnabled
        public Integer leads = 0;
        @AuraEnabled
        public Integer demandPct = 0;
    }

    public class Dashboard {
        @AuraEnabled
        public Integer upcomingEvents = 0;
        @AuraEnabled
        public Integer seatsFilled = 0;
        @AuraEnabled
        public Integer capacity = 0;
        @AuraEnabled
        public Integer demand = 0;
        @AuraEnabled
        public Integer overflow = 0;
        @AuraEnabled
        public Integer leadsCaptured = 0;
        @AuraEnabled
        public Integer pendingRequests = 0;
        @AuraEnabled
        public Integer fillPct = 0;
        @AuraEnabled
        public List<EventRow> events = new List<EventRow>();
        @AuraEnabled
        public List<TypeRow> byType = new List<TypeRow>();
    }

    /** Everything the dashboard screen shows: totals, one row per event (last 180 days and upcoming, at most 200) and one row per event type. */
    @AuraEnabled
    public static Dashboard getDashboard() {
        Dashboard d = new Dashboard();
        Map<String, TypeRow> types = new Map<String, TypeRow>();
        Map<String, String> colorByType = new Map<String, String>();
        for (Gatherly_Type__c ty : [SELECT Name, Line_Color__c FROM Gatherly_Type__c ORDER BY Name]) {
            colorByType.put(ty.Name, ty.Line_Color__c);
            TypeRow t = new TypeRow();
            t.eventType = ty.Name;
            t.typeColor = ty.Line_Color__c;
            types.put(ty.Name, t);
        }
        Datetime now = System.now();
        for (Product2 e : [
            SELECT Id, Name, Type_Name__c, Status__c, Start__c, Venue__r.Name, Capacity__c, Seats_Booked__c,
                VIP_Seats_Given__c, Pending_Request_Seats__c, Pending_Requests__c, Interested_Seats__c,
                Total_Demand__c, Overflow_Demand__c
            FROM Product2
            WHERE Is_Event__c = TRUE AND (Start__c = LAST_N_DAYS:180 OR Start__c >= :now)
            ORDER BY Start__c
            LIMIT 200
        ]) {
            EventRow r = new EventRow();
            r.id = e.Id;
            r.name = e.Name;
            r.eventType = e.Type_Name__c;
            r.typeColor = colorByType.get(e.Type_Name__c);
            r.status = e.Status__c;
            r.startsAt = e.Start__c;
            r.isPast = e.Start__c < now;
            r.venue = e.Venue__r.Name;
            r.capacity = n(e.Capacity__c);
            r.booked = n(e.Seats_Booked__c);
            r.vip = n(e.VIP_Seats_Given__c);
            r.pending = n(e.Pending_Request_Seats__c);
            r.interested = n(e.Interested_Seats__c);
            r.demand = n(e.Total_Demand__c);
            r.overflow = n(e.Overflow_Demand__c);
            r.fillPct = pct(r.booked, r.capacity); // extra VIP seats sit on top of capacity, so they are not part of the fill
            r.demandPct = pct(r.demand, r.capacity);
            advise(r, now);
            d.events.add(r);

            if (!r.isPast && r.status == 'Published') {
                d.upcomingEvents++;
                d.pendingRequests += n(e.Pending_Requests__c);
            }
            d.seatsFilled += r.booked;
            d.capacity += r.capacity;
            d.demand += r.demand;
            d.overflow += r.overflow;

            TypeRow t = types.get(e.Type_Name__c);
            if (t != null) {
                t.events++;
                t.capacity += r.capacity;
                t.filled += r.booked;
                t.demand += r.demand;
            }
        }
        for (AggregateResult ar : [
            SELECT Event__r.Type_Name__c type, COUNT(Id) cnt
            FROM Opportunity
            WHERE Lead__c != NULL AND StageName IN ('Interested', 'Rejected')
            GROUP BY Event__r.Type_Name__c
        ]) {
            TypeRow t = types.get((String) ar.get('type'));
            if (t != null) {
                t.leads = (Integer) ar.get('cnt');
            }
            d.leadsCaptured += (Integer) ar.get('cnt');
        }
        for (TypeRow t : types.values()) {
            t.demandPct = pct(t.demand, t.capacity);
            if (t.events > 0) {
                d.byType.add(t); // only types we actually run
            }
        }
        d.fillPct = pct(d.seatsFilled, d.capacity);
        return d;
    }

    /** Picks the advice line and colour for one event. The first rule that matches wins, so the order matters. */
    @TestVisible
    private static void advise(EventRow r, Datetime now) {
        if (r.status != 'Published') {
            r.advice = 'Draft - not on sale';
            r.tone = 'neutral';
        } else if (r.demandPct >= 150) {
            r.advice = 'Demand is ' + r.demandPct + '% of seats - book a bigger venue next time';
            r.tone = 'hot';
        } else if (r.overflow > 0) {
            r.advice = r.overflow + ' more people wanted in - run it again';
            r.tone = 'warm';
        } else if (r.fillPct >= 80) {
            r.advice = 'Selling fast';
            r.tone = 'good';
        } else if (!r.isPast && r.startsAt < now.addDays(14) && r.fillPct < 40) {
            r.advice = 'Low sign-ups - promote it';
            r.tone = 'cold';
        } else {
            r.advice = 'On track';
            r.tone = 'neutral';
        }
    }

    private static Integer n(Decimal d) {
        return d == null ? 0 : d.intValue();
    }

    private static Integer pct(Integer part, Integer whole) {
        return whole == null || whole == 0 ? 0 : (Integer) Math.round(100.0 * part / whole);
    }
}
