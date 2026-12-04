/**
 * Checks a Cloudflare Turnstile answer with Cloudflare. The secret key is never in the repo: it lives in the Gatherly Secret custom
 * metadata record "Captcha" (Setup > Custom Metadata Types > Gatherly Secret > Manage Records). The public site key is in Gatherly
 * Setting. No secret configured = nothing passes, so the form fails closed.
 */
public without sharing class GatherlyCaptcha {
    @TestVisible
    private static String secretOverride; // tests cannot create the secret record

    public static String siteKey() {
        return GatherlyPayments.settings()?.Captcha_Site_Key__c;
    }

    public static Boolean verify(String token) {
        String secret = secretOverride != null ? secretOverride : Gatherly_Secret__mdt.getInstance('Captcha')?.Secret_Value__c;
        if (String.isBlank(secret)) {
            throw new GatherlyService.GatherlyException('The spam check is not set up yet, so the form cannot be sent. Please email us instead.');
        }
        if (String.isBlank(token)) {
            return false;
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint('https://challenges.cloudflare.com/turnstile/v0/siteverify');
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
        req.setBody('secret=' + EncodingUtil.urlEncode(secret, 'UTF-8') + '&response=' + EncodingUtil.urlEncode(token, 'UTF-8'));
        req.setTimeout(10000);
        HttpResponse res = new Http().send(req);
        if (res.getStatusCode() != 200) {
            return false;
        }
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        return body.get('success') == true;
    }
}
