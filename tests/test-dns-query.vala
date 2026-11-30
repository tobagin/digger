/*
 * digger-vala - DNS lookup tool with GTK interface
 * Copyright (C) 2024-2026 Thiago Fernandes
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */

using Digger;

void test_endpoint_parsing () {
    string host;
    int port;

    assert_true (ValidationUtils.parse_dns_server_endpoint ("10.0.0.53", out host, out port));
    assert_cmpstr (host, CompareOperator.EQ, "10.0.0.53");
    assert_cmpint (port, CompareOperator.EQ, 0);

    assert_true (ValidationUtils.parse_dns_server_endpoint ("10.0.0.53:5353", out host, out port));
    assert_cmpstr (host, CompareOperator.EQ, "10.0.0.53");
    assert_cmpint (port, CompareOperator.EQ, 5353);

    assert_true (ValidationUtils.parse_dns_server_endpoint ("10.0.0.53#853", out host, out port));
    assert_cmpstr (host, CompareOperator.EQ, "10.0.0.53");
    assert_cmpint (port, CompareOperator.EQ, 853);

    assert_true (ValidationUtils.parse_dns_server_endpoint ("2001:4860:4860::8888", out host, out port));
    assert_cmpstr (host, CompareOperator.EQ, "2001:4860:4860::8888");
    assert_cmpint (port, CompareOperator.EQ, 0);

    assert_true (ValidationUtils.parse_dns_server_endpoint ("[::1]:5353", out host, out port));
    assert_cmpstr (host, CompareOperator.EQ, "::1");
    assert_cmpint (port, CompareOperator.EQ, 5353);

    assert_true (ValidationUtils.parse_dns_server_endpoint ("[2001:4860:4860::8888]#5353", out host, out port));
    assert_cmpstr (host, CompareOperator.EQ, "2001:4860:4860::8888");
    assert_cmpint (port, CompareOperator.EQ, 5353);

    assert_true (ValidationUtils.parse_dns_server_endpoint ("dns.corp.local:5300", out host, out port));
    assert_cmpstr (host, CompareOperator.EQ, "dns.corp.local");
    assert_cmpint (port, CompareOperator.EQ, 5300);

    // Invalid ports and malformed addresses
    assert_false (ValidationUtils.parse_dns_server_endpoint ("10.0.0.53:0", out host, out port));
    assert_false (ValidationUtils.parse_dns_server_endpoint ("10.0.0.53:65536", out host, out port));
    assert_false (ValidationUtils.parse_dns_server_endpoint ("10.0.0.53:abc", out host, out port));
    assert_false (ValidationUtils.parse_dns_server_endpoint ("[::1]", out host, out port) == false);
    assert_false (ValidationUtils.parse_dns_server_endpoint ("-f/etc/passwd", out host, out port));
    assert_false (ValidationUtils.parse_dns_server_endpoint ("8.8.8.8 +trace", out host, out port));
}

void test_domain_validation () {
    assert_true (DnsQuery.is_valid_domain ("example.com"));
    assert_true (DnsQuery.is_valid_domain ("_dmarc.example.com"));
    assert_true (DnsQuery.is_valid_domain ("2001:4860:4860::8888"));
    assert_true (DnsQuery.is_valid_domain ("::1"));

    // Reject bogus colon strings that aren't IPv6, and dig flag injection
    assert_false (DnsQuery.is_valid_domain ("foo:bar"));
    assert_false (DnsQuery.is_valid_domain ("a:b +trace"));
    assert_false (DnsQuery.is_valid_domain ("-f/etc/passwd"));
    assert_false (DnsQuery.is_valid_domain (""));
}

void test_build_dig_command_custom_port () {
    string[] args = DnsQuery.build_dig_command (
        "internal.corp.example",
        RecordType.A,
        "10.0.0.53:5353",
        false,
        false,
        false,
        true,
        5
    );

    assert_cmpstr (args[0], CompareOperator.EQ, "dig");
    assert_cmpstr (args[1], CompareOperator.EQ, "@10.0.0.53");
    assert_cmpstr (args[2], CompareOperator.EQ, "-p");
    assert_cmpstr (args[3], CompareOperator.EQ, "5353");
    assert_cmpstr (args[4], CompareOperator.EQ, "internal.corp.example");
    assert_cmpstr (args[5], CompareOperator.EQ, "A");
    assert_cmpstr (args[6], CompareOperator.EQ, "+dnssec");
    assert_cmpstr (args[7], CompareOperator.EQ, "+nocrypto");
    assert_cmpstr (args[8], CompareOperator.EQ, "+time=5");
}

void test_parse_dig_metadata_and_flags () {
    string sample = """
; <<>> DiG 9.20.29 <<>> example.com A +dnssec
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 12345
;; flags: qr aa rd ra ad tc; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 1

;; ANSWER SECTION:
example.com.		300	IN	A	93.184.216.34

;; Query time: 17 msec
;; SERVER: 127.0.0.53#53(127.0.0.53) (UDP)
""";

    var result = new QueryResult ();
    DnsQuery.parse_dig_output (sample, result);

    assert_cmpint (result.status, CompareOperator.EQ, QueryStatus.SUCCESS);
    assert_true (result.dnssec_ad_flag);
    assert_true (result.is_authoritative);
    assert_true (result.is_truncated);
    assert_cmpstr (result.responding_server, CompareOperator.EQ, "127.0.0.53");
    assert_cmpfloat (result.query_time_ms, CompareOperator.EQ, 17.0);
    assert_cmpint (result.answer_section.size, CompareOperator.EQ, 1);
    assert_cmpstr (result.answer_section[0].value, CompareOperator.EQ, "93.184.216.34");
}

void test_parse_dig_non_default_server_port () {
    string sample = """
;; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 100
;; flags: qr rd ra; QUERY: 1, ANSWER: 0, AUTHORITY: 0, ADDITIONAL: 0
;; Query time: 4 msec
;; SERVER: 10.0.0.53#5353(10.0.0.53) (UDP)
""";

    var result = new QueryResult ();
    DnsQuery.parse_dig_output (sample, result);

    assert_cmpint (result.status, CompareOperator.EQ, QueryStatus.NXDOMAIN);
    assert_false (result.dnssec_ad_flag);
    assert_cmpstr (result.responding_server, CompareOperator.EQ, "10.0.0.53#5353");
}

void test_parse_txt_preserves_spaces_and_mx_priority () {
    var txt = DnsQuery.parse_dns_record_line (
        "example.com.\t300\tIN\tTXT\t\"v=spf1   include:_spf.example.com  ~all\""
    );
    assert_nonnull (txt);
    assert_cmpint (txt.record_type, CompareOperator.EQ, RecordType.TXT);
    assert_cmpint (txt.ttl, CompareOperator.EQ, 300);
    assert_cmpstr (txt.value, CompareOperator.EQ, "\"v=spf1   include:_spf.example.com  ~all\"");

    var mx = DnsQuery.parse_dns_record_line ("example.com.\t600\tIN\tMX\t10\tmail.example.com.");
    assert_nonnull (mx);
    assert_cmpint (mx.record_type, CompareOperator.EQ, RecordType.MX);
    assert_cmpint (mx.priority, CompareOperator.EQ, 10);
    assert_cmpstr (mx.value, CompareOperator.EQ, "mail.example.com.");
}

void test_parse_dig_error_statuses () {
    assert_cmpint (DnsQuery.parse_dig_error ("", ";; connection timed out; no servers could be reached"),
                   CompareOperator.EQ, QueryStatus.TIMEOUT);
    assert_cmpint (DnsQuery.parse_dig_error ("status: REFUSED", ""),
                   CompareOperator.EQ, QueryStatus.REFUSED);
    assert_cmpint (DnsQuery.parse_dig_error ("status: SERVFAIL", ""),
                   CompareOperator.EQ, QueryStatus.SERVFAIL);
    assert_cmpint (DnsQuery.parse_dig_error ("status: NXDOMAIN", ""),
                   CompareOperator.EQ, QueryStatus.NXDOMAIN);
}

void test_command_generator () {
    var gen = CommandGenerator.get_instance ();

    // Default server must NOT emit "@'System default'"
    var def_res = new QueryResult ();
    def_res.domain = "example.com";
    def_res.query_type = RecordType.A;
    def_res.dns_server = "System default";
    string cmd = gen.generate_dig_command (def_res);
    assert_false (cmd.contains ("System default"));
    assert_cmpstr (cmd, CompareOperator.EQ, "dig 'example.com' A");

    // Custom server with port, DNSSEC, and trace
    var custom_res = new QueryResult ();
    custom_res.domain = "internal.corp.example";
    custom_res.query_type = RecordType.AAAA;
    custom_res.dns_server = "10.0.0.53:5353";
    custom_res.request_dnssec = true;
    custom_res.trace_path = true;
    string custom_cmd = gen.generate_dig_command (custom_res);
    assert_cmpstr (custom_cmd, CompareOperator.EQ, "dig @'10.0.0.53' -p 5353 'internal.corp.example' AAAA +trace +dnssec");

    // Reverse lookup via generate_dig_command
    var rev_res = new QueryResult ();
    rev_res.domain = "8.8.8.8";
    rev_res.query_type = RecordType.PTR;
    rev_res.dns_server = "1.1.1.1";
    rev_res.reverse_lookup = true;
    assert_cmpstr (gen.generate_dig_command (rev_res), CompareOperator.EQ, "dig @'1.1.1.1' -x '8.8.8.8'");
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/dns-query/endpoint_parsing", test_endpoint_parsing);
    Test.add_func ("/dns-query/domain_validation", test_domain_validation);
    Test.add_func ("/dns-query/build_dig_command_custom_port", test_build_dig_command_custom_port);
    Test.add_func ("/dns-query/parse_metadata_and_flags", test_parse_dig_metadata_and_flags);
    Test.add_func ("/dns-query/parse_non_default_server_port", test_parse_dig_non_default_server_port);
    Test.add_func ("/dns-query/parse_txt_and_mx", test_parse_txt_preserves_spaces_and_mx_priority);
    Test.add_func ("/dns-query/parse_dig_error_statuses", test_parse_dig_error_statuses);
    Test.add_func ("/command-generator/generate_dig_command", test_command_generator);

    return Test.run ();
}
