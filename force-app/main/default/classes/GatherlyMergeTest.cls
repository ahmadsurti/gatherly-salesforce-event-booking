// Tests for GatherlyMergeHandler: merging Leads, Contacts and Accounts keeps the losing email, phone and name.
@IsTest
private class GatherlyMergeTest {
    private static Database.DMLOptions soft() {
        Database.DMLOptions o = new Database.DMLOptions();
        o.duplicateRuleHeader.allowSave = true;
        return o;
    }

    @IsTest
    static void mergedLeadsKeepTheLosersEmailAndPhone() {
        Lead a = new Lead(FirstName = 'Dipak', LastName = 'Rathod', Company = 'evoqtech', Email = 'a@example.com', Phone = '111');
        Lead b = new Lead(FirstName = 'dI', LastName = 'raTHOD', Company = 'evoqTECH', Email = 'b@example.com', Phone = '222', Other_Emails__c = 'old@example.com');
        Database.insert(new List<Lead>{ a, b }, soft());
        Test.startTest();
        Database.merge(a, b.Id);
        Test.stopTest();
        Lead kept = [SELECT Email, Phone, Other_Emails__c, Other_Phones__c FROM Lead WHERE Id = :a.Id];
        System.assertEquals('a@example.com', kept.Email);
        System.assertEquals('b@example.com; old@example.com', kept.Other_Emails__c);
        System.assertEquals('222', kept.Other_Phones__c);
    }

    @IsTest
    static void mergedContactsKeepTheLosersEmail() {
        Account acc = new Account(Name = 'LJ University');
        insert acc;
        Contact a = new Contact(FirstName = 'Dipak', LastName = 'Rathod', Email = 'a@example.com', AccountId = acc.Id);
        Contact b = new Contact(FirstName = 'Dipak', LastName = 'Rathod', Email = 'b@example.com', AccountId = acc.Id);
        Database.insert(new List<Contact>{ a, b }, soft());
        Test.startTest();
        Database.merge(a, b.Id);
        Test.stopTest();
        System.assertEquals('b@example.com', [SELECT Other_Emails__c FROM Contact WHERE Id = :a.Id].Other_Emails__c);
    }

    @IsTest
    static void mergedAccountsKeepTheLosersNameAndPhone() {
        Account a = new Account(Name = 'LJ University', Phone = '111');
        Account b = new Account(Name = 'L.J. Univ', Phone = '222');
        Database.insert(new List<Account>{ a, b }, soft());
        Test.startTest();
        Database.merge(a, b.Id);
        Test.stopTest();
        Account kept = [SELECT Other_Names__c, Other_Phones__c FROM Account WHERE Id = :a.Id];
        System.assertEquals('222', kept.Other_Phones__c);
        System.assertEquals('L.J. Univ', kept.Other_Names__c);
    }

    @IsTest
    static void aPlainDeleteChangesNothing() {
        Lead a = new Lead(LastName = 'Solo', Company = 'x', Email = 'a@example.com');
        insert a;
        delete a;
        System.assertEquals(0, [SELECT COUNT() FROM Lead WHERE Id = :a.Id]);
    }
}
