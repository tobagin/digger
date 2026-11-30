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

void test_dnsbl_reverse_ip () {
    assert_cmpstr (DnsblService.reverse_ip ("1.2.3.4"), CompareOperator.EQ, "4.3.2.1");
    assert_cmpstr (DnsblService.reverse_ip ("192.168.10.25"), CompareOperator.EQ, "25.10.168.192");

    // Reject invalid IPv4, IPv6, and hostnames
    assert_null (DnsblService.reverse_ip ("example.com"));
    assert_null (DnsblService.reverse_ip ("999.1.2.3"));
    assert_null (DnsblService.reverse_ip ("2001:db8::1"));
    assert_null (DnsblService.reverse_ip ("1.2.3"));
    assert_null (DnsblService.reverse_ip (""));
}

void test_monitor_watch_keys_and_status () {
    var default_watch = new MonitorWatch ("example.com", RecordType.A);
    var vpn_watch = new MonitorWatch ("example.com", RecordType.A, "10.0.0.53");
    var aaaa_watch = new MonitorWatch ("example.com", RecordType.AAAA, " 10.0.0.53 ");

    assert_cmpstr (default_watch.dns_server, CompareOperator.EQ, "");
    assert_cmpstr (vpn_watch.dns_server, CompareOperator.EQ, "10.0.0.53");
    assert_cmpstr (aaaa_watch.dns_server, CompareOperator.EQ, "10.0.0.53");

    // Different resolvers for the same domain & type get distinct keys
    assert_cmpstr (default_watch.key (), CompareOperator.NE, vpn_watch.key ());
    assert_cmpstr (vpn_watch.key (), CompareOperator.NE, aaaa_watch.key ());

    assert_cmpstr (default_watch.status_line (), CompareOperator.EQ, "Not checked yet");
    default_watch.last_status = "empty";
    assert_cmpstr (default_watch.status_line (), CompareOperator.EQ, "No records found");
    default_watch.last_status = "failed";
    assert_cmpstr (default_watch.status_line (), CompareOperator.EQ, "Lookup failed");
    default_watch.last_status = "ok";
    default_watch.last_signature = "10.42.0.15";
    assert_cmpstr (default_watch.status_line (), CompareOperator.EQ, "10.42.0.15");
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/dnsbl/reverse_ip", test_dnsbl_reverse_ip);
    Test.add_func ("/monitor/watch_keys_and_status", test_monitor_watch_keys_and_status);

    return Test.run ();
}
