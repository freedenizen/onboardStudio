import Foundation

// MARK: - The sources (#942)

// Each but the last three was asked for a picture of a public circuit, and its capabilities document and licence were
// read, on 2026-12-22. (Those three want a key: `AerialPhotoSource+Key.swift`.) All answer white where they have no photo, but the USGS, whose pictures are transparent there,
// and Switzerland's, which shows ground across the border; one of tiles has none there. Never one of Apple's, Google's, Bing's, Esri's or
// HERE's here: their terms forbid measuring on their pictures.

extension AerialPhotoSource {
    /// In order of preference.
    public static let all: [AerialPhotoSource] =
        [usgs, netherlands, spain, france] + germany + [
            portugal, switzerland, flanders, wallonia, austria, czechia, slovenia, estonia, newBrunswick, japan,
            denmark, finland, newZealand,
        ]

    /// The United States without Alaska and Hawaii. In the public domain; the service asks to be named.
    public static let usgs = AerialPhotoSource(
        id: "USGS NAIP", place: "United States", publisher: "US Geological Survey",
        credit: "Aerial photos: USGS, USDA, The National Map", photoCredit: "USGS NAIP",
        page: "https://apps.nationalmap.gov/basemap/", country: "US", area: .degrees(-124.83, 24.48, -66.85, 49.58),
        endpoint: "https://imagery.nationalmap.gov/arcgis/rest/services/USGSNAIPImagery/ImageServer",
        service: .imageServer, maximumPixels: 4_000)

    /// CC BY 4.0, to be credited to Beeldmateriaal.nl, which its page on the photos asks for. The service says
    /// 2,500 pixels a side.
    static let netherlands = AerialPhotoSource(
        id: "Luchtfoto Beeldmateriaal", place: "Netherlands", publisher: "Dutch Kadaster (PDOK)",
        credit: "Beeldmateriaal.nl, CC BY 4.0", page: "https://www.beeldmateriaal.nl/dataroom", country: "NL",
        area: .degrees(3.17, 50.58, 7.49, 53.64), endpoint: "https://service.pdok.nl/hwh/luchtfotorgb/wms/v1_0",
        service: .webMap(version: .v111, layer: "Actueel_orthoHR"), maximumPixels: 2_000)

    /// CC BY 4.0, with the credit in the form the Sistema Cartográfico Nacional sets.
    static let spain = AerialPhotoSource(
        id: "PNOA", place: "Spain", publisher: "Spanish Instituto Geográfico Nacional",
        credit: "PNOA CC-BY 4.0 scne.es", page: "https://www.scne.es/", country: "ES",
        area: .degrees(-19, 27, 5, 44), endpoint: "https://www.ign.es/wms-inspire/pnoa-ma",
        service: .webMap(version: .v111, layer: "OI.OrthoimageCoverage"), maximumPixels: 4_000)

    /// Licence Ouverte 2.0: the source and the date of the data. Its 1.1.1 refuses, so 1.3.0. The island of
    /// Corsica is in; the overseas departments have country codes of their own.
    static let france = AerialPhotoSource(
        id: "BD ORTHO", place: "France", publisher: "French Institut national de l’information géographique (IGN)",
        credit: "IGN – BD ORTHO ({year}), Licence Ouverte 2.0",
        page: "https://www.data.gouv.fr/datasets/bd-ortho-r", country: "FR", area: .degrees(-5.3, 41.2, 9.7, 51.2),
        endpoint: "https://data.geopf.fr/wms-r/wms",
        service: .webMap(version: .v130, layer: "HR.ORTHOIMAGERY.ORTHOPHOTOS"), maximumPixels: 4_000)

    /// Mainland, 2018. CC BY 4.0, with the words the Direção-Geral do Território sets.
    static let portugal = AerialPhotoSource(
        id: "Ortos 2018", place: "Portugal", publisher: "Portuguese Direção-Geral do Território",
        credit: "Fonte: Direção-Geral do Território (DGT), CC BY 4.0", page: "https://www.dgterritorio.gov.pt/",
        country: "PT", area: .degrees(-9.6, 36.9, -6.1, 42.2),
        endpoint: "https://cartografia.dgterritorio.gov.pt/wms/ortos2018",
        service: .webMap(version: .v111, layer: "Ortos2018-RGB"), maximumPixels: 4_000)

    /// Free geodata of swisstopo: any use, the source named.
    static let switzerland = AerialPhotoSource(
        id: "SWISSIMAGE", place: "Switzerland", publisher: "Swiss Federal Office of Topography (swisstopo)",
        credit: "©swisstopo",
        page: "https://www.swisstopo.admin.ch/en/terms-of-use-free-geodata-and-geoservices", country: "CH",
        area: .degrees(5.9, 45.8, 10.6, 47.9), endpoint: "https://wms.geo.admin.ch/",
        service: .webMap(version: .v111, layer: "ch.swisstopo.swissimage"), maximumPixels: 4_000)

    /// Flanders and Brussels. The Flemish model licence for free reuse, with the credit its record sets.
    static let flanders = AerialPhotoSource(
        id: "Luchtopnamen Digitaal Vlaanderen", place: "Belgium, Flanders and Brussels",
        publisher: "Flemish agency Digitaal Vlaanderen", credit: "Bron: Luchtopnamen Digitaal Vlaanderen",
        page: "https://metadata.vlaanderen.be/srv/api/records/088a9e65-83c7-4154-8078-ac2309bf41a2", country: "BE",
        area: .degrees(2.54, 50.67, 5.92, 51.51), endpoint: "https://geo.api.vlaanderen.be/OMWRGBMRVL/wms",
        service: .webMap(version: .v111, layer: "Ortho"), maximumPixels: 2_000)

    /// The south of Belgium. CC BY 4.0, on condition that the source is cited: the citation of its record, whose
    /// address is the page. Its date is left out, being that of the photos there were when the record was written
    /// and not of those the service gives now.
    static let wallonia = AerialPhotoSource(
        id: "SPW Orthophotos", place: "Belgium, Wallonia", publisher: "Service public de Wallonie (SPW)",
        credit: "Source : Service public de Wallonie (SPW) - Orthophotos - Vues aériennes les plus récentes, CC BY 4.0",
        page: "https://geodata.wallonie.be/id/dfc9f3a2-adff-4b7f-ab77-8a890c4cabbb", country: "BE",
        area: .degrees(2.84, 49.49, 6.41, 50.82),
        endpoint: "https://geoservices.wallonie.be/arcgis/rest/services/IMAGERIE/ORTHO_LAST/MapServer",
        service: .mapServer, maximumPixels: 4_000)

    /// CC BY 4.0, with the words basemap.at sets, linked to it. The year of the flight is on the photo in small
    /// pale figures every 250 m or so.
    static let austria = AerialPhotoSource(
        id: "basemap.at Orthofoto", place: "Austria", publisher: "Austrian provinces’ basemap.at",
        credit: "Data source: basemap.at, CC BY 4.0", page: "https://basemap.at/", country: "AT",
        area: .degrees(8.78, 46.35, 17.5, 49.04),
        endpoint: "https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857",
        service: .tiles(.init(order: .rowFirst, ending: "jpeg", zooms: 0...19)), maximumPixels: 4_000)

    /// CC BY 4.0.
    static let czechia = AerialPhotoSource(
        id: "ČÚZK Ortofoto", place: "Czechia", publisher: "Czech Office for Surveying, Mapping and Cadastre (ČÚZK)",
        credit: "© ČÚZK, Ortofoto České republiky, CC BY 4.0",
        page: "https://geoportal.cuzk.gov.cz/Default.aspx?mode=TextMeta&text=ortofoto_info&side=ortofoto",
        country: "CZ",
        area: .degrees(12.05, 48.5, 18.9, 51.1),
        endpoint: "https://ags.cuzk.gov.cz/arcgis1/services/ORTOFOTO/MapServer/WMSServer",
        service: .webMap(version: .v111, layer: "0"), maximumPixels: 4_000)

    /// CC BY 4.0. The terms want the authority, the kind of data and the time it is of "or the date of the state of
    /// the collection" (datum stanja zbirke podatkov). When the photo was taken the service does not say, so it is
    /// the second, in their words.
    static let slovenia = AerialPhotoSource(
        id: "GURS DOF025", place: "Slovenia", publisher: "Slovenian Surveying and Mapping Authority (GURS)",
        credit: "Geodetska uprava Republike Slovenije, ortofoto[, stanje zbirke podatkov {date}], CC BY 4.0",
        page: "https://www.e-prostor.gov.si/dostopi/javni-dostop/", country: "SI",
        area: .degrees(13.35, 45.4, 16.65, 46.9), endpoint: "https://ipi.eprostor.gov.si/wms-si-gurs-dts/wms",
        service: .webMap(version: .v111, layer: "SI.GURS.ZPDZ:DOF025"), maximumPixels: 4_000)

    /// The authority's open data licence: what it is, the day it was got and who gives it, with the licence. More
    /// than some 3,000 pixels a side are answered with a message drawn on white.
    static let estonia = AerialPhotoSource(
        id: "Estonian Orthophoto", place: "Estonia", publisher: "Estonian Land and Spatial Development Board",
        credit: "Orthophoto[ {date}], Republic of Estonia Land and Spatial Development Board",
        page: "https://geoportaal.maaruum.ee/opendata-licence", country: "EE", area: .degrees(21.7, 57.5, 28.25, 59.75),
        endpoint: "https://teenus.maaamet.ee/ows/alusandmed-mix",
        service: .webMap(version: .v111, layer: "OI_ORTOFOTO"), maximumPixels: 2_000)

    /// The one province of Canada found to have its photos open, under its own Open Government Licence, whose words
    /// these are.
    static let newBrunswick = AerialPhotoSource(
        id: "GeoNB Imagery", place: "Canada, New Brunswick", publisher: "New Brunswick mapping service (GeoNB)",
        credit: "Contains information licensed under the Open Government Licence – New Brunswick",
        page: "https://www.gnb.ca/en/campaign/geonb/open-government-license.html", country: "CA",
        area: .degrees(-69.1, 44.5, -63.7, 48.1),
        endpoint: "https://geonb.snb.ca/arcgis/rest/services/GeoNB_Basemap_Imagery/MapServer",
        service: .mapServer, maximumPixels: 4_000)

    /// Public Data License 1.0 with the GSI's terms: the tiles named and that they were made into something else,
    /// linked to the list of them. The box ends north of the one island whose picture is a satellite company's
    /// and wants a credit of its own.
    static let japan = AerialPhotoSource(
        id: "GSI seamlessphoto", place: "Japan", publisher: "Geospatial Information Authority of Japan (GSI)",
        credit: "地理院タイル（全国最新写真）を加工して作成, Geospatial Information Authority of Japan (国土地理院), PDL1.0",
        page: "https://maps.gsi.go.jp/development/ichiran.html", country: "JP", area: .degrees(122.9, 24, 149, 45.6),
        endpoint: "https://cyberjapandata.gsi.go.jp/xyz/seamlessphoto",
        service: .tiles(.init(order: .columnFirst, ending: "jpg", zooms: 14...18)), maximumPixels: 4_000)

    // MARK: Germany, a service for each state

    /// Twelve of the sixteen states: Schleswig-Holstein, Hamburg, Bremen and Saxony-Anhalt are not in, as their
    /// services could not be reached to be checked. The boxes are the services' own, and overlap.
    static let germany: [AerialPhotoSource] = [
        state(
            "Baden-Württemberg", id: "LGL-BW DOP20", agency: "LGL",
            credit: "LGL-BW ({year}), dl-de/by-2-0, www.lgl-bw.de",
            page: "https://www.lgl-bw.de/", area: .degrees(7.45, 47.5, 10.55, 49.85),
            endpoint: "https://owsproxy.lgl-bw.de/owsproxy/ows/WMS_LGL-BW_ATKIS_DOP_20_C", layer: "IMAGES_DOP_20_RGB"),
        state(
            "Bavaria", id: "Bayern DOP20", agency: "LDBV",
            credit: "Bayerische Vermessungsverwaltung – www.geodaten.bayern.de, CC BY 4.0",
            page: "https://www.geodaten.bayern.de/", area: .degrees(8.95, 47.16, 14.04, 50.59),
            endpoint: "https://geoservices.bayern.de/od/wms/dop/v1/dop20", layer: "by_dop20c"),
        state(
            "Berlin and Brandenburg", id: "BB-BE DOP20", agency: "LGB",
            credit: "© GeoBasis-DE/LGB, dl-de/by-2-0; © Geoportal Berlin, dl-de/by-2-0",
            page: "https://geobasis-bb.de/", area: .degrees(11.22, 51.3, 14.78, 53.58),
            endpoint: "https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms", layer: "bebb_dop20c"),
        // No credit is asked for: any use is allowed without conditions (§ 18 HVGG).
        state(
            "Hesse", id: "Hessen DOP20", agency: "HVBG", credit: "HVBG Hessen, DOP20",
            page: "https://hvbg.hessen.de/", area: .degrees(7.69, 49.37, 10.28, 51.67),
            endpoint: "https://www.gds-srv.hessen.de/cgi-bin/lika-services/ogc-free-images.ows", layer: "he_dop_rgb",
            maximumPixels: 3_000),
        state(
            "Lower Saxony", id: "LGLN DOP20", agency: "LGLN", credit: "LGLN ({year}), CC BY 4.0",
            page: "https://www.lgln.niedersachsen.de/", area: .degrees(6.5, 51.15, 11.76, 54.15),
            endpoint: "https://opendata.lgln.niedersachsen.de/doorman/noauth/dop_wms", layer: "ni_dop20"),
        // Each picture has "© GeoBasis-DE/M-V" in its corner, well outside the track.
        state(
            "Mecklenburg-Western Pomerania", id: "MV DOP", agency: "LAiV",
            credit: "© GeoBasis-DE/M-V ({year}), CC BY 4.0", page: "https://www.laiv-mv.de/",
            area: .degrees(10.33, 53.03, 14.48, 54.83), endpoint: "https://www.geodaten-mv.de/dienste/adv_dop",
            layer: "mv_dop"),
        // dl-de/zero-2-0: no credit is asked for.
        state(
            "North Rhine-Westphalia", id: "Geobasis NRW DOP", agency: "Geobasis NRW",
            credit: "Geobasis NRW, dl-de/zero-2-0", page: "https://www.bezreg-koeln.nrw.de/geobasis-nrw",
            area: .degrees(5.72, 50.15, 9.54, 52.61), endpoint: "https://www.wms.nrw.de/geobasis/wms_nw_dop",
            layer: "nw_dop_rgb"),
        state(
            "Rhineland-Palatinate", id: "LVermGeoRP DOP20", agency: "LVermGeo",
            credit: "©GeoBasis-DE / LVermGeoRP ({year}), dl-de/by-2-0, http://www.lvermgeo.rlp.de",
            page: "https://www.lvermgeo.rlp.de/", area: .degrees(6.03, 48.89, 8.62, 51.01),
            endpoint: "https://geo4.service24.rlp.de/wms/rp_dop20.fcgi", layer: "rp_dop20"),
        // The credit in the form of the LVGL's terms (6. Schutzrechte), which its page is.
        state(
            "Saarland", id: "LVGL-SL DOP20", agency: "LVGL",
            credit: "© GeoBasis DE/LVGL-SL ({year}) - http://www.govdata.de/dl-de/by-2-0",
            page: "https://www.shop.lvgl.saarland.de/index.php?Itemid=292", area: .degrees(6.34, 49.08, 7.44, 49.66),
            endpoint: "https://geoportal.saarland.de/freewms/dop2020", layer: "sl_dop2020"),
        state(
            "Saxony", id: "GeoSN DOP20", agency: "GeoSN", credit: "Quelle: GeoSN, dl-de/by-2-0",
            page: "https://www.landesvermessung.sachsen.de/allgemeine-nutzungsbedingungen-8954.html",
            area: .degrees(11.78, 50.15, 15.09, 51.73),
            endpoint: "https://geodienste.sachsen.de/wms_geosn_dop-rgb/guest", layer: "sn_dop_020"),
        state(
            "Thuringia", id: "GDI-Th DOP", agency: "TLBG", credit: "© GDI-Th, CC BY 4.0",
            page: "https://geoportal.thueringen.de/", area: .degrees(9.85, 50.15, 12.72, 51.67),
            endpoint: "https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP", layer: "th_dop"),
    ]

    // Only ever called from the list above, where the labels say what each is.
    // swiftlint:disable:next function_parameter_count
    private static func state(
        _ name: String, id: String, agency: String, credit: String, page: String,
        area: GeoBox, endpoint: String, layer: String,
        maximumPixels: Int = 4_000
    ) -> AerialPhotoSource {
        AerialPhotoSource(
            id: id, place: "Germany, \(name)", publisher: "mapping agency of \(name) (\(agency))", credit: credit,
            page: page, country: "DE", area: area, endpoint: endpoint, service: .webMap(version: .v111, layer: layer),
            maximumPixels: maximumPixels)
    }

    /// For the constants here, which the tests hold to being good.
    init(
        id: String, place: String, publisher: String, credit: String, photoCredit: String? = nil, page: String,
        country: String, area: GeoBox, endpoint: String,
        service: Service, maximumPixels: Int, key: KeyNeed? = nil, measuringOnly: MeasuringOnly? = nil
    ) {
        self.id = id
        self.place = place
        self.publisher = publisher
        creditLine = credit
        self.photoCredit = photoCredit
        creditURL = URL(string: page) ?? URL(filePath: "/")
        countries = [country]
        self.area = area
        self.endpoint = URLComponents(string: endpoint) ?? URLComponents()
        self.service = service
        self.maximumPixels = maximumPixels
        self.key = key
        self.measuringOnly = measuringOnly
    }
}

extension GeoBox {
    /// West, south, east and north, for the constants above, which the tests hold to being a box.
    static func degrees(_ west: Double, _ south: Double, _ east: Double, _ north: Double) -> GeoBox {
        GeoBox(checkedWest: west, south: south, east: east, north: north)
    }

    private init(checkedWest west: Double, south: Double, east: Double, north: Double) {
        self.west = west
        self.south = south
        self.east = east
        self.north = north
    }
}
