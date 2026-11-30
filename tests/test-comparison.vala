/*
 * digger-vala - DNS Server Comparison unit tests
 * Copyright (C) 2024-2026 Thiago Fernandes
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */

using Digger;

// ---- Helpers ----

QueryResult make_result (string server, QueryStatus status, double query_time_ms, DnsRecord[]? records = null) {
    var qr = new QueryResult ();
    qr.domain = "example.com";
    qr.query_type = RecordType.A;
    qr.dns_server = server;
    qr.status = status;
    qr.query_time_ms = query_time_ms;
    if (records != null) {
        foreach (var rec in records) {
            qr.answer_section.add (rec);
        }
    }
    return qr;
}

// ---- Discrepancy Detection Tests ----

void test_single_and_empty_results_no_discrepancy () {
    var empty = new ComparisonResult ("example.com", RecordType.A);
    assert (!empty.has_discrepancies ());
    assert (!empty.has_status_discrepancies ());
    assert (empty.get_common_record_keys ().size == 0);

    var single = new ComparisonResult ("example.com", RecordType.A);
    var rec = new DnsRecord ("example.com.", RecordType.A, 300, "93.184.216.34");
    single.add_result (make_result ("8.8.8.8", QueryStatus.SUCCESS, 15.0, { rec }));
    assert (!single.has_discrepancies ());
    assert (!single.has_status_discrepancies ());
    assert (single.is_record_shared (rec));
}

void test_order_independent_equality () {
    var comp = new ComparisonResult ("example.com", RecordType.A);
    var r1a = new DnsRecord ("example.com.", RecordType.A, 300, "1.1.1.10");
    var r1b = new DnsRecord ("example.com.", RecordType.A, 300, "2.2.2.20");
    var r2a = new DnsRecord ("example.com.", RecordType.A, 120, "2.2.2.20");
    var r2b = new DnsRecord ("example.com.", RecordType.A, 120, "1.1.1.10");

    comp.add_result (make_result ("8.8.8.8", QueryStatus.SUCCESS, 12.0, { r1a, r1b }));
    comp.add_result (make_result ("10.0.0.53", QueryStatus.SUCCESS, 8.0, { r2a, r2b }));

    assert (!comp.has_status_discrepancies ());
    assert (!comp.has_discrepancies ());

    var common = comp.get_common_record_keys ();
    assert (common.size == 2);
    assert (comp.is_record_shared (r1a));
    assert (comp.is_record_shared (r1b));
    assert (comp.get_discrepancy_summary ().contains ("consistent"));
}

void test_value_mismatch_detected () {
    var comp = new ComparisonResult ("app.corp.example", RecordType.A);
    var pub_rec = new DnsRecord ("app.corp.example.", RecordType.A, 300, "203.0.113.10");
    var vpn_rec = new DnsRecord ("app.corp.example.", RecordType.A, 60, "10.20.30.40");

    comp.add_result (make_result ("1.1.1.1", QueryStatus.SUCCESS, 18.0, { pub_rec }));
    comp.add_result (make_result ("10.0.0.53", QueryStatus.SUCCESS, 5.0, { vpn_rec }));

    assert (!comp.has_status_discrepancies ());
    assert (comp.has_discrepancies ());
    assert (comp.get_common_record_keys ().size == 0);
    assert (!comp.is_record_shared (pub_rec));
    assert (!comp.is_record_shared (vpn_rec));
    assert (comp.get_discrepancy_summary ().contains ("different DNS records"));
}

void test_count_mismatch_and_partial_overlap () {
    var comp = new ComparisonResult ("cdn.example.com", RecordType.A);
    var shared = new DnsRecord ("cdn.example.com.", RecordType.A, 60, "93.184.216.34");
    var extra = new DnsRecord ("cdn.example.com.", RecordType.A, 60, "93.184.216.35");

    comp.add_result (make_result ("8.8.8.8", QueryStatus.SUCCESS, 20.0, { shared, extra }));
    comp.add_result (make_result ("1.1.1.1", QueryStatus.SUCCESS, 10.0, { shared }));

    assert (!comp.has_status_discrepancies ());
    assert (comp.has_discrepancies ());

    var common = comp.get_common_record_keys ();
    assert (common.size == 1);
    assert (comp.is_record_shared (shared));
    assert (!comp.is_record_shared (extra));
}

void test_mx_priority_mismatch_detected () {
    var comp = new ComparisonResult ("example.com", RecordType.MX);
    var mx1 = new DnsRecord ("example.com.", RecordType.MX, 300, "mail.example.com.", 10);
    var mx2 = new DnsRecord ("example.com.", RecordType.MX, 300, "mail.example.com.", 20);

    comp.add_result (make_result ("8.8.8.8", QueryStatus.SUCCESS, 15.0, { mx1 }));
    comp.add_result (make_result ("1.1.1.1", QueryStatus.SUCCESS, 14.0, { mx2 }));

    assert (comp.has_discrepancies ());
    assert (!comp.is_record_shared (mx1));
    assert (!comp.is_record_shared (mx2));
}

void test_status_mismatch_nodata_vs_nxdomain () {
    // Regression: both have 0 answer records, but status differs (SUCCESS/NODATA vs NXDOMAIN)
    var comp = new ComparisonResult ("internal.example.com", RecordType.AAAA);
    comp.add_result (make_result ("10.0.0.53", QueryStatus.SUCCESS, 6.0, {}));
    comp.add_result (make_result ("8.8.8.8", QueryStatus.NXDOMAIN, 14.0, {}));

    assert (comp.has_status_discrepancies ());
    assert (comp.has_discrepancies ());
    assert (comp.get_common_record_keys ().size == 0);
    assert (comp.get_discrepancy_summary ().contains ("statuses"));
}

void test_status_mismatch_nodata_vs_timeout () {
    var comp = new ComparisonResult ("example.com", RecordType.TXT);
    comp.add_result (make_result ("1.1.1.1", QueryStatus.SUCCESS, 12.0, {}));
    comp.add_result (make_result ("100.100.100.100", QueryStatus.TIMEOUT, 10000.0, {}));

    assert (comp.has_status_discrepancies ());
    assert (comp.has_discrepancies ());
}

void test_split_dns_success_vs_nxdomain () {
    var comp = new ComparisonResult ("git.internal.corp", RecordType.A);
    var internal_ip = new DnsRecord ("git.internal.corp.", RecordType.A, 60, "10.0.5.12");

    comp.add_result (make_result ("10.0.0.53", QueryStatus.SUCCESS, 4.0, { internal_ip }));
    comp.add_result (make_result ("8.8.8.8", QueryStatus.NXDOMAIN, 16.0, {}));

    assert (comp.has_status_discrepancies ());
    assert (comp.has_discrepancies ());
    assert (comp.get_common_record_keys ().size == 0);
    assert (!comp.is_record_shared (internal_ip));
    assert (comp.get_discrepancy_summary ().contains ("split-DNS"));
}

void test_status_mismatch_nxdomain_vs_servfail () {
    var comp = new ComparisonResult ("broken.invalid", RecordType.A);
    comp.add_result (make_result ("8.8.8.8", QueryStatus.NXDOMAIN, 11.0, {}));
    comp.add_result (make_result ("10.0.0.53", QueryStatus.SERVFAIL, 25.0, {}));

    assert (comp.has_status_discrepancies ());
    assert (comp.has_discrepancies ());
}

void test_matching_nxdomain_no_discrepancy () {
    var comp = new ComparisonResult ("nonexistent.invalid", RecordType.A);
    comp.add_result (make_result ("8.8.8.8", QueryStatus.NXDOMAIN, 11.0, {}));
    comp.add_result (make_result ("1.1.1.1", QueryStatus.NXDOMAIN, 9.0, {}));

    assert (!comp.has_status_discrepancies ());
    assert (!comp.has_discrepancies ());
}

// ---- Performance Stats Tests ----

void test_performance_stats_with_custom_and_failed_servers () {
    var comp = new ComparisonResult ("example.com", RecordType.A);
    comp.add_result (make_result ("", QueryStatus.SUCCESS, 0.0, {}));
    comp.add_result (make_result ("10.0.0.53", QueryStatus.SUCCESS, 40.0, {}));
    comp.add_result (make_result ("8.8.8.8", QueryStatus.TIMEOUT, 10000.0, {}));

    var fastest = comp.get_fastest_result ();
    var slowest = comp.get_slowest_result ();
    assert (fastest != null && fastest.dns_server == "");
    assert (slowest != null && slowest.dns_server == "10.0.0.53");
    assert (comp.get_average_query_time () == 20.0);
}

void test_performance_stats_all_failed () {
    var comp = new ComparisonResult ("nope.invalid", RecordType.A);
    comp.add_result (make_result ("8.8.8.8", QueryStatus.NXDOMAIN, 10.0, {}));
    comp.add_result (make_result ("10.0.0.53", QueryStatus.TIMEOUT, 5000.0, {}));

    assert (comp.get_fastest_result () == null);
    assert (comp.get_slowest_result () == null);
    assert (comp.get_average_query_time () == 0.0);
}

// ---- Custom Server List & Normalization Tests ----

void test_custom_server_list_in_manager () {
    var mgr = ComparisonManager.get_instance ();
    var servers = new Gee.ArrayList<string> ();
    servers.add ("");
    servers.add ("10.0.0.53");
    servers.add ("100.100.100.100");
    servers.add ("2606:4700:4700::1111");
    servers.add ("dns.corp.internal");

    mgr.set_servers (servers);
    var configured = mgr.get_servers ();
    assert (configured.size == 5);
    assert (configured[0] == "");
    assert (configured[1] == "10.0.0.53");
    assert (configured[2] == "100.100.100.100");
    assert (configured[3] == "2606:4700:4700::1111");
    assert (configured[4] == "dns.corp.internal");
}

void test_server_normalization_and_deduplication () {
    assert (ComparisonManager.normalize_server ("  10.0.0.53  ") == "10.0.0.53");
    assert (ComparisonManager.normalize_server ("DNS.Corp.Internal.") == "dns.corp.internal");
    assert (ComparisonManager.normalize_server ("2001:4860:4860:0:0:0:0:8888") ==
            ComparisonManager.normalize_server ("2001:4860:4860::8888"));
    assert (ComparisonManager.normalize_server ("   ") == "");

    var existing = new Gee.ArrayList<string> ();
    existing.add ("8.8.8.8");
    existing.add ("10.0.0.53");
    existing.add ("2001:4860:4860::8888");
    existing.add ("dns.corp.internal");

    assert (ComparisonManager.is_duplicate_server ("8.8.8.8", existing));
    assert (ComparisonManager.is_duplicate_server (" 10.0.0.53 ", existing));
    assert (ComparisonManager.is_duplicate_server ("2001:4860:4860:0000:0000:0000:0000:8888", existing));
    assert (ComparisonManager.is_duplicate_server ("DNS.CORP.INTERNAL.", existing));
    assert (!ComparisonManager.is_duplicate_server ("100.100.100.100", existing));
    assert (!ComparisonManager.is_duplicate_server ("dns2.corp.internal", existing));
}

void test_custom_server_validation () {
    assert (ValidationUtils.validate_dns_server ("10.0.0.53"));
    assert (ValidationUtils.validate_dns_server ("100.100.100.100"));
    assert (ValidationUtils.validate_dns_server ("2606:4700:4700::1111"));
    assert (ValidationUtils.validate_dns_server ("dns.corp.internal"));
    assert (ValidationUtils.validate_dns_server ("resolver.vpn.local."));

    assert (!ValidationUtils.validate_dns_server (""));
    assert (!ValidationUtils.validate_dns_server ("   "));
    assert (!ValidationUtils.validate_dns_server ("not a valid server"));
    assert (!ValidationUtils.validate_dns_server ("-bad-host"));
    assert (!ValidationUtils.validate_dns_server ("http://10.0.0.53"));
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/comparison/discrepancies/single_and_empty", test_single_and_empty_results_no_discrepancy);
    Test.add_func ("/comparison/discrepancies/order_independent_equality", test_order_independent_equality);
    Test.add_func ("/comparison/discrepancies/value_mismatch", test_value_mismatch_detected);
    Test.add_func ("/comparison/discrepancies/count_mismatch_and_overlap", test_count_mismatch_and_partial_overlap);
    Test.add_func ("/comparison/discrepancies/mx_priority_mismatch", test_mx_priority_mismatch_detected);
    Test.add_func ("/comparison/discrepancies/status_nodata_vs_nxdomain", test_status_mismatch_nodata_vs_nxdomain);
    Test.add_func ("/comparison/discrepancies/status_nodata_vs_timeout", test_status_mismatch_nodata_vs_timeout);
    Test.add_func ("/comparison/discrepancies/split_dns_success_vs_nxdomain", test_split_dns_success_vs_nxdomain);
    Test.add_func ("/comparison/discrepancies/status_nxdomain_vs_servfail", test_status_mismatch_nxdomain_vs_servfail);
    Test.add_func ("/comparison/discrepancies/matching_nxdomain", test_matching_nxdomain_no_discrepancy);
    Test.add_func ("/comparison/stats/mixed_with_zero_ms", test_performance_stats_with_custom_and_failed_servers);
    Test.add_func ("/comparison/stats/all_failed", test_performance_stats_all_failed);
    Test.add_func ("/comparison/servers/custom_list", test_custom_server_list_in_manager);
    Test.add_func ("/comparison/servers/normalization_and_dedup", test_server_normalization_and_deduplication);
    Test.add_func ("/comparison/servers/validation", test_custom_server_validation);

    return Test.run ();
}
