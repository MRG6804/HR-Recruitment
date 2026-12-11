/**
 * HR360SiteService
 * Finds active sites (Experience Cloud or Salesforce Sites), discovers the default page path dynamically,
 * and builds the final exam URL.
 */
public with sharing class HR360SiteService {

    public static final String TYPE_EXP = 'exp';
    public static final String TYPE_SF = 'sf';

    @TestVisible private static List<SiteOption> testSites;

    public class SiteOption {
        @AuraEnabled public String id;
        @AuraEnabled public String name;
        @AuraEnabled public String baseUrl;
        @AuraEnabled public String defaultPath;
    }

    public static Boolean isValidType(String siteType) {
        return siteType == TYPE_EXP || siteType == TYPE_SF;
    }

    public static Boolean isValidPath(String path) {
        return String.isNotBlank(path) && path.startsWith('/') && path.trim().length() > 1 && !path.containsWhitespace();
    }

    public static String buildUrl(String baseUrl, String path) {
        if (String.isBlank(baseUrl)) {
            return null;
        }
        return baseUrl.removeEnd('/') + (path != null ? path : '');
    }

    public static List<SiteOption> getActiveSites(String siteType) {
        if (testSites != null) {
            return testSites;
        }
        return siteType == TYPE_SF ? getSalesforceSites() : getExperienceSites();
    }

    public static SiteOption findSite(String siteType, String siteId) {
        for (SiteOption s : getActiveSites(siteType)) {
            if (s.id == siteId) {
                return s;
            }
        }
        return null;
    }

    // Dynamic SOQL keeps the package installable in orgs where Experience Cloud is not enabled.
    private static List<SiteOption> getExperienceSites() {
        List<SiteOption> options = new List<SiteOption>();
        Map<Id, SiteOption> byNetworkId = new Map<Id, SiteOption>();
        try {
            for (SObject n : Database.query('SELECT Id, Name FROM Network WHERE Status = \'Live\' ORDER BY Name')) {
                Id netId = (Id) n.get('Id');
                SiteOption o = new SiteOption();
                o.id = (String) netId;
                o.name = (String) n.get('Name');
                o.baseUrl = fromLoginUrl(System.Network.getLoginUrl(netId));
                options.add(o);
                byNetworkId.put(netId, o);
            }
            if (!byNetworkId.isEmpty()) {
                populateExperienceDefaultPaths(byNetworkId);
            }
        } catch (QueryException e) {
            // Experience Cloud is not enabled in this org: no sites to list.
        }
        return options;
    }

    private static void populateExperienceDefaultPaths(Map<Id, SiteOption> byNetworkId) {
        Set<Id> networkIds = byNetworkId.keySet();
        try {
            String navQuery =
                'SELECT Target, NavigationLinkSet.NetworkId '
                + 'FROM NavigationMenuItem '
                + 'WHERE NavigationLinkSet.NetworkId IN :networkIds '
                + 'AND Type = \'InternalLink\' '
                + 'AND Status IN (\'Live\', \'Draft\') '
                + 'ORDER BY Status DESC, NavigationLinkSet.CreatedDate DESC, Position ASC';
            for (SObject item : Database.query(navQuery)) {
                SObject linkSet = item.getSObject('NavigationLinkSet');
                if (linkSet == null) {
                    continue;
                }
                Id netId = (Id) linkSet.get('NetworkId');
                String target = (String) item.get('Target');
                SiteOption opt = byNetworkId.get(netId);
                if (opt != null && String.isBlank(opt.defaultPath) && isValidPath(target)) {
                    opt.defaultPath = target;
                }
            }
        } catch (QueryException e) {
            // NavigationMenuItem may not be accessible in all contexts.
        }
    }

    private static List<SiteOption> getSalesforceSites() {
        List<SiteOption> options = new List<SiteOption>();
        Map<Id, Site> sites = new Map<Id, Site>([
            SELECT Id, MasterLabel, UrlPathPrefix
            FROM Site
            WHERE Status = 'Active' AND SiteType = 'Visualforce'
            ORDER BY MasterLabel
        ]);
        if (sites.isEmpty()) {
            return options;
        }
        Map<Id, String> domains = new Map<Id, String>();
        for (DomainSite ds : [SELECT SiteId, Domain.Domain FROM DomainSite WHERE SiteId IN :sites.keySet()]) {
            domains.put(ds.SiteId, ds.Domain.Domain);
        }

        List<ApexPage> pages = [
            SELECT Name
            FROM ApexPage
            ORDER BY IsAvailableInTouch DESC, Name ASC
            LIMIT 1
        ];
        String defaultPath = pages.isEmpty() ? null : '/' + pages[0].Name;

        for (Site s : sites.values()) {
            if (!domains.containsKey(s.Id)) {
                continue;
            }
            SiteOption o = new SiteOption();
            o.id = s.Id;
            o.name = s.MasterLabel;
            o.baseUrl = 'https://' + domains.get(s.Id)
                + (String.isNotBlank(s.UrlPathPrefix) ? '/' + s.UrlPathPrefix : '');
            o.defaultPath = defaultPath;
            options.add(o);
        }
        return options;
    }

    // https://domain/prefix/s/login -> https://domain/prefix/s
    @TestVisible
    private static String fromLoginUrl(String loginUrl) {
        return loginUrl == null ? null : loginUrl.replaceFirst('(?i)/login/?(\\?.*)?$', '');
    }
}
