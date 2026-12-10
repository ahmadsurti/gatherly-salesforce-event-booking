/**
 * Tests for GatherlyQr, the QR code drawing used for tickets (through GatherlyTicket). Scenarios:
 *  - the grids match fingerprints of grids that an independent QR reader accepted (version 1, and version 6 for a real ticket link);
 *  - a ticket link fits the largest supported code (41 x 41);
 *  - the email table has one row per code row, and runs of equal cells share one cell;
 *  - text that is too long is refused.
 */
@IsTest
private class GatherlyQrTest {
    static String fingerprint(String text) {
        String rows = String.join(GatherlyQr.rows(GatherlyQr.encode(text)), '\n');
        return EncodingUtil.convertToHex(Crypto.generateDigest('SHA1', Blob.valueOf(rows)));
    }

    // The two fingerprints below are the grids this encoder drew when the QR codes were decoded back to the same text
    // by an independent reader (OpenCV) and the check bytes were compared with a reference Reed-Solomon library.
    @IsTest
    static void gridsAreTheOnesTheReferenceReaderAccepted() {
        Assert.areEqual('2ac49d618d9dc955f10f4a768772cfd7877778f8', fingerprint('gatherly'), 'version 1');
        Assert.areEqual(
            'd0ef1bc8696b0f7979171706f7a49fa782d1aacb',
            fingerprint('https://orgfarm-f671cb47f6-dev-ed.develop.my.site.com/gatherly/?ticket=0123456789abcdef0123456789abcdef'),
            'version 6, the size of a real ticket link'
        );
    }

    @IsTest
    static void ticketLinkFitsInTheLargestSupportedCode() {
        String link = GatherlyTicket.link(GatherlyPayments.token());
        Assert.areEqual(41, GatherlyQr.encode(link).n, 'version 6 is 41 x 41 modules');
    }

    @IsTest
    static void emailTableHasOneRowPerModuleRowAndRunsShareACell() {
        GatherlyQr.Grid g = GatherlyQr.encode(GatherlyTicket.link(GatherlyPayments.token()));
        String html = GatherlyQr.html(g, 4);
        Assert.areEqual(41 + 8, html.countMatches('<tr>'), '41 rows and a 4 row border above and below');
        Assert.isTrue(html.contains('background-color:#000000'), 'dark cells are coloured');
        Assert.isTrue(html.length() < 60000, 'runs of equal modules share one cell');
    }

    @IsTest
    static void textThatIsTooLongIsRefused() {
        try {
            GatherlyQr.encode('x'.repeat(200));
            Assert.fail('200 characters do not fit');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(e.getMessage().contains('too long'));
        }
    }
}
