/**
 * "Add to calendar" for a ticket. Google Calendar and the map are plain links built here. Apple Calendar (iPhone, Mac) and Outlook want
 * a file, so this class also serves one: GET https://<site domain>/services/apexrest/gatherly/calendar?token=<ticket token> answers with
 * a .ics (text/calendar), which a phone offers to add straight to the calendar. The ticket page and both ticket emails link to these.
 * The token is the ticket's own secret, the same one the QR code holds, so only the ticket holder can fetch the file.
 *
 * Who calls it: GatherlyTicket.lookup builds the links (mapUrl, googleUrl, icsUrl) that the ticket page and emails show, and the
 * @HttpGet method download serves the file and the redirects. It uses GatherlyTicket.lookup to find the ticket and its event.
 */
@RestResource(urlMapping='/gatherly/calendar/*')
global without sharing class GatherlyCalendar {
    private static final String GOOGLE_CALENDAR = 'https://calendar.google.com/calendar/render?action=TEMPLATE';
    private static final String UTC_STAMP = 'yyyyMMdd\'T\'HHmmss\'Z\'';
    private static final Integer FOLD_AT = 73; // a calendar line may be 75 bytes; the rest continues on the next line

    /** ?token=<ticket token>[&type=google|map]: no type gives the .ics file; google and map send the guest on to Google (email buttons use these). */
    @HttpGet
    global static void download() {
        RestResponse res = RestContext.response;
        String token = RestContext.request.params.get('token');
        String type = RestContext.request.params.get('type');
        GatherlyTicket.Info i = GatherlyTicket.lookup(token);
        if (i.state != 'VALID') {
            res.statusCode = 404;
            return;
        }
        if (type == 'google' || type == 'map') {
            res.statusCode = 302;
            res.addHeader('Location', type == 'google' ? i.googleUrl : i.mapUrl);
            return;
        }
        res.addHeader('Content-Type', 'text/calendar; charset=utf-8');
        res.addHeader('Content-Disposition', 'inline; filename="gatherly-' + i.reference + '.ics"');
        res.responseBody = Blob.valueOf(ics(i, GatherlyTicket.link(token)));
    }

    /** The address of the .ics file for a ticket (on the site domain, so a phone can open it). */
    public static String icsUrl(String token) {
        return GatherlyTicket.SITE.removeEnd('gatherly/') + 'services/apexrest/gatherly/calendar?token=' + token;
    }

    /** A prefilled "add event" link for Google Calendar. */
    public static String googleUrl(GatherlyTicket.Info i, String ticketLink) {
        return GOOGLE_CALENDAR + '&text=' + enc(i.eventName) + '&dates=' + stamp(i.eventStart) + '/' + stamp(endOf(i)) + '&details=' + enc(details(i, ticketLink))
            + '&location=' + enc(place(i));
    }

    /** The exact place the organizer pasted when making the event; with none (or not an https link) a search for the venue and address. */
    public static String mapUrl(GatherlyTicket.Info i, String organizerLink) {
        if (organizerLink != null && organizerLink.toLowerCase().startsWith('https://')) {
            return organizerLink;
        }
        return 'https://www.google.com/maps/search/?api=1&query=' + enc(place(i));
    }

    /** The calendar file: one event, a reminder the day before and one three hours before. */
    @TestVisible
    private static String ics(GatherlyTicket.Info i, String ticketLink) {
        List<String> lines = new List<String>{
            'BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Gatherly//Tickets//EN', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH', 'BEGIN:VEVENT',
            'UID:' + i.reference + '-' + i.seatLabels + '@gatherly', // the same ticket added twice updates one entry instead of making two
            'DTSTAMP:' + stamp(Datetime.now()),
            'DTSTART:' + stamp(i.eventStart),
            'DTEND:' + stamp(endOf(i)),
            'SUMMARY:' + esc(i.eventName),
            'LOCATION:' + esc(place(i)),
            'DESCRIPTION:' + esc(details(i, ticketLink)),
            'URL:' + ticketLink,
            'BEGIN:VALARM', 'ACTION:DISPLAY', 'DESCRIPTION:' + esc(i.eventName + ' is tomorrow'), 'TRIGGER:-P1D', 'END:VALARM',
            'BEGIN:VALARM', 'ACTION:DISPLAY', 'DESCRIPTION:' + esc(i.eventName + ' starts in 3 hours'), 'TRIGGER:-PT3H', 'END:VALARM',
            'END:VEVENT', 'END:VCALENDAR'
        };
        List<String> out = new List<String>();
        for (String l : lines) {
            while (l.length() > FOLD_AT) {
                out.add(l.left(FOLD_AT));
                l = ' ' + l.substring(FOLD_AT);
            }
            out.add(l);
        }
        return String.join(out, '\r\n') + '\r\n';
    }

    private static String details(GatherlyTicket.Info i, String ticketLink) {
        // the calendar entry is where people look on the day: the ticket and the way there are one tap away
        return 'Your ticket: ' + ticketLink + '\nDirections: ' + i.mapUrl + '\n\nGatherly ' + i.reference + ', ticket ' + i.seatLabels + '. Show the code at the entrance.';
    }

    private static String place(GatherlyTicket.Info i) {
        return i.venueName + ', ' + i.address;
    }

    private static Datetime endOf(GatherlyTicket.Info i) {
        return i.eventEnd == null ? i.eventStart.addHours(2) : i.eventEnd;
    }

    private static String stamp(Datetime d) {
        return d.formatGmt(UTC_STAMP);
    }

    private static String enc(String s) {
        return EncodingUtil.urlEncode(s, 'UTF-8');
    }

    /** Calendar text: a backslash, semicolon, comma or new line would otherwise end the field. */
    private static String esc(String s) {
        return s.replace('\\', '\\\\').replace(';', '\\;').replace(',', '\\,').replace('\n', '\\n');
    }
}
