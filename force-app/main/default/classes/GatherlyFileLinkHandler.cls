/**
 * Pictures attached (as Files) to an event or speaker get a public link, and the links are stamped on the record,
 * because guests on the site cannot read Files themselves. The stamps are recomputed whenever a File is attached,
 * removed from the record, or deleted, so the site always matches what the organizer sees under Files.
 *   event:   Image_URL__c = newest picture, Image_URLs__c = every picture (newest first, one per line, max 4).
 *            The site picks the portrait one for the wide card and the landscape one for narrow screens.
 *   speaker: Photo_URL__c = newest picture.
 * An event that loses its last picture stays published; the site simply shows the type's artwork again.
 *
 * Who calls it: GatherlyFileLinkTrigger (a File is attached or removed) and GatherlyDocumentTrigger (a File is deleted). The stamped
 * URLs are read by GatherlyEventView and GatherlyCardData for the site, and the "needs a picture to publish" rule in
 * GatherlyEventTriggerHandler checks Image_URL__c.
 */
public without sharing class GatherlyFileLinkHandler {
    private static final Set<String> IMAGE_TYPES = new Set<String>{ 'png', 'jpg', 'jpeg', 'gif', 'webp' };
    private static final Integer MAX_EVENT_IMAGES = 4;
    private static Set<Id> pendingFromDelete = new Set<Id>();

    private static Set<Id> relevant(Set<Id> ids) {
        String eventPrefix = Product2.SObjectType.getDescribe().getKeyPrefix();
        String speakerPrefix = Event_Speaker__c.SObjectType.getDescribe().getKeyPrefix();
        Set<Id> out = new Set<Id>();
        for (Id i : ids) {
            String p = ((String) i).left(3);
            if (p == eventPrefix || p == speakerPrefix) {
                out.add(i);
            }
        }
        return out;
    }

    /** A File was attached to a record or removed from one (the link row is new or gone). */
    public static void afterLinkChange(List<ContentDocumentLink> links) {
        Set<Id> ids = new Set<Id>();
        for (ContentDocumentLink l : links) {
            ids.add(l.LinkedEntityId);
        }
        restamp(relevant(ids));
    }

    /** A File is about to be deleted for good: remember which records it was on. */
    public static void beforeDocumentDelete(Set<Id> docIds) {
        Set<Id> ids = new Set<Id>();
        for (ContentDocumentLink l : [SELECT LinkedEntityId FROM ContentDocumentLink WHERE ContentDocumentId IN :docIds]) {
            ids.add(l.LinkedEntityId);
        }
        pendingFromDelete.addAll(relevant(ids));
    }

    public static void afterDocumentDelete() {
        Set<Id> ids = pendingFromDelete;
        pendingFromDelete = new Set<Id>();
        restamp(ids);
    }

    private static void restamp(Set<Id> entityIds) {
        if (entityIds.isEmpty()) {
            return;
        }
        String eventPrefix = Product2.SObjectType.getDescribe().getKeyPrefix();

        // every image File that is still on those records, newest first
        List<ContentDocumentLink> all = [
            SELECT LinkedEntityId, ContentDocumentId, ContentDocument.Title, ContentDocument.FileExtension,
                ContentDocument.LatestPublishedVersionId, ContentDocument.CreatedDate
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :entityIds
            ORDER BY ContentDocument.CreatedDate DESC, ContentDocumentId DESC
        ];
        Set<Id> docIds = new Set<Id>();
        for (ContentDocumentLink l : all) {
            String ext = l.ContentDocument.FileExtension;
            if (ext != null && IMAGE_TYPES.contains(ext.toLowerCase())) {
                docIds.add(l.ContentDocumentId);
            }
        }

        Map<Id, String> urlByDoc = new Map<Id, String>();
        if (!docIds.isEmpty()) {
            for (ContentDistribution d : [SELECT ContentDocumentId, ContentDownloadUrl FROM ContentDistribution WHERE ContentDocumentId IN :docIds]) {
                urlByDoc.put(d.ContentDocumentId, d.ContentDownloadUrl);
            }
            List<ContentDistribution> toMake = new List<ContentDistribution>();
            Set<Id> made = new Set<Id>();
            for (ContentDocumentLink l : all) {
                if (docIds.contains(l.ContentDocumentId) && !urlByDoc.containsKey(l.ContentDocumentId) && made.add(l.ContentDocumentId)) {
                    toMake.add(
                        new ContentDistribution(
                            Name = l.ContentDocument.Title.left(100),
                            ContentVersionId = l.ContentDocument.LatestPublishedVersionId,
                            PreferencesAllowViewInBrowser = true,
                            PreferencesLinkLatestVersion = true,
                            PreferencesNotifyOnVisit = false,
                            PreferencesAllowOriginalDownload = true
                        )
                    );
                }
            }
            if (!toMake.isEmpty()) {
                insert as system toMake;
                for (ContentDistribution d : [SELECT ContentDocumentId, ContentDownloadUrl FROM ContentDistribution WHERE Id IN :toMake]) {
                    urlByDoc.put(d.ContentDocumentId, d.ContentDownloadUrl);
                }
            }
        }

        Map<Id, List<String>> urlsByEntity = new Map<Id, List<String>>();
        for (ContentDocumentLink l : all) {
            String url = urlByDoc.get(l.ContentDocumentId); // only image Files have an entry
            if (url != null) {
                if (!urlsByEntity.containsKey(l.LinkedEntityId)) {
                    urlsByEntity.put(l.LinkedEntityId, new List<String>());
                }
                urlsByEntity.get(l.LinkedEntityId).add(url);
            }
        }

        // records with no picture left are cleared, so the site stops showing a deleted picture
        List<Product2> events = new List<Product2>();
        List<Event_Speaker__c> speakers = new List<Event_Speaker__c>();
        for (Id entityId : entityIds) {
            List<String> urls = urlsByEntity.containsKey(entityId) ? urlsByEntity.get(entityId) : new List<String>();
            Boolean isEvent = ((String) entityId).left(3) == eventPrefix;
            if (isEvent) {
                while (urls.size() > MAX_EVENT_IMAGES) {
                    urls.remove(urls.size() - 1);
                }
                events.add(
                    new Product2(
                        Id = entityId,
                        Image_URL__c = urls.isEmpty() ? null : urls[0],
                        Image_URLs__c = urls.isEmpty() ? null : String.join(urls, '\n')
                    )
                );
            } else {
                speakers.add(new Event_Speaker__c(Id = entityId, Photo_URL__c = urls.isEmpty() ? null : urls[0]));
            }
        }
        update as system events;
        update as system speakers;
    }
}
