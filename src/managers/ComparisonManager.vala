/*
 * digger-vala - DNS lookup tool with GTK interface
 * Copyright (C) 2024-2026 Thiago Fernandes
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */

namespace Digger {
    public class ComparisonResult : Object {
        public string domain { get; set; }
        public RecordType record_type { get; set; }
        public Gee.ArrayList<QueryResult> server_results { get; set; }
        public DateTime timestamp { get; set; }

        public ComparisonResult (string domain, RecordType record_type) {
            this.domain = domain;
            this.record_type = record_type;
            this.server_results = new Gee.ArrayList<QueryResult> ();
            this.timestamp = new DateTime.now_local ();
        }

        public void add_result (QueryResult result) {
            server_results.add (result);
        }

        public static string get_record_key (DnsRecord record) {
            return @"$(record.record_type.to_string ()):$(record.get_display_value ())";
        }

        public bool has_status_discrepancies () {
            if (server_results.size < 2) {
                return false;
            }

            QueryStatus first_status = server_results[0].status;
            for (int i = 1; i < server_results.size; i++) {
                if (server_results[i].status != first_status) {
                    return true;
                }
            }

            return false;
        }

        public bool has_discrepancies () {
            if (server_results.size < 2) {
                return false;
            }

            // First check: different query statuses (e.g. SUCCESS with 0 answers vs NXDOMAIN or TIMEOUT)
            if (has_status_discrepancies ()) {
                return true;
            }

            // Second check: different number of records
            int first_count = server_results[0].answer_section.size;
            foreach (var result in server_results) {
                if (result.answer_section.size != first_count) {
                    return true;
                }
            }

            // Third check: compare sets of values (order-independent)
            var first_set = new Gee.HashSet<string> ();
            foreach (var record in server_results[0].answer_section) {
                first_set.add (get_record_key (record));
            }

            // Compare each other server's set with the first
            for (int i = 1; i < server_results.size; i++) {
                var result = server_results[i];
                var result_set = new Gee.HashSet<string> ();
                foreach (var record in result.answer_section) {
                    result_set.add (get_record_key (record));
                }

                // Check if sets are equal (same records, regardless of order)
                if (result_set.size != first_set.size) {
                    return true;
                }

                foreach (var item in first_set) {
                    if (!result_set.contains (item)) {
                        return true;  // First set has something result set doesn't
                    }
                }
            }

            return false;
        }

        public Gee.HashSet<string> get_common_record_keys () {
            var common = new Gee.HashSet<string> ();
            if (server_results.size == 0) {
                return common;
            }

            if (server_results[0].status != QueryStatus.SUCCESS) {
                return common;
            }

            foreach (var record in server_results[0].answer_section) {
                common.add (get_record_key (record));
            }

            for (int i = 1; i < server_results.size; i++) {
                var result = server_results[i];
                if (result.status != QueryStatus.SUCCESS) {
                    common.clear ();
                    return common;
                }

                var result_keys = new Gee.HashSet<string> ();
                foreach (var record in result.answer_section) {
                    result_keys.add (get_record_key (record));
                }

                var to_remove = new Gee.ArrayList<string> ();
                foreach (var key in common) {
                    if (!result_keys.contains (key)) {
                        to_remove.add (key);
                    }
                }
                foreach (var key in to_remove) {
                    common.remove (key);
                }
            }

            return common;
        }

        public bool is_record_shared (DnsRecord record) {
            if (server_results.size < 2) {
                return true;
            }
            return get_common_record_keys ().contains (get_record_key (record));
        }

        public string get_discrepancy_summary () {
            if (!has_discrepancies ()) {
                return "All compared DNS servers returned consistent results";
            }

            bool status_diff = has_status_discrepancies ();
            bool has_any_answers = false;
            foreach (var result in server_results) {
                if (result.answer_section.size > 0) {
                    has_any_answers = true;
                    break;
                }
            }

            if (status_diff && has_any_answers) {
                return "Resolvers returned different statuses and answers (possible split-DNS)";
            } else if (status_diff) {
                return "Resolvers returned different response statuses (e.g., NOERROR vs NXDOMAIN or failure)";
            } else {
                return "Resolvers returned different DNS records (possible split-DNS, GeoDNS, or propagation delay)";
            }
        }

        public QueryResult? get_fastest_result () {
            if (server_results.size == 0) {
                return null;
            }

            QueryResult? fastest = null;
            double fastest_time = double.MAX;

            foreach (var result in server_results) {
                if (result.status == QueryStatus.SUCCESS && result.query_time_ms < fastest_time) {
                    fastest = result;
                    fastest_time = result.query_time_ms;
                }
            }

            return fastest;
        }

        public QueryResult? get_slowest_result () {
            if (server_results.size == 0) {
                return null;
            }

            QueryResult? slowest = null;
            double slowest_time = -1;

            foreach (var result in server_results) {
                if (result.status == QueryStatus.SUCCESS && result.query_time_ms > slowest_time) {
                    slowest = result;
                    slowest_time = result.query_time_ms;
                }
            }

            return slowest;
        }

        public double get_average_query_time () {
            if (server_results.size == 0) {
                return 0;
            }

            double total = 0;
            int count = 0;

            foreach (var result in server_results) {
                if (result.status == QueryStatus.SUCCESS) {
                    total += result.query_time_ms;
                    count++;
                }
            }

            return count > 0 ? total / count : 0;
        }
    }

    public class ComparisonManager : Object {
        private static ComparisonManager? instance = null;
        private DnsQuery? dns_query = null;
        private Gee.ArrayList<string> dns_servers;

        public signal void comparison_progress (uint completed, uint total);
        public signal void comparison_completed (ComparisonResult result);
        public signal void comparison_error (string error_message);

        private ComparisonManager () {
            dns_servers = new Gee.ArrayList<string> ();
        }

        public static ComparisonManager get_instance () {
            if (instance == null) {
                instance = new ComparisonManager ();
            }
            return instance;
        }

        public static string normalize_server (string server) {
            if (server == null) {
                return "";
            }
            string trimmed = server.strip ();
            if (trimmed.length == 0) {
                return "";
            }

            string host;
            int port;
            if (ValidationUtils.parse_dns_server_endpoint (trimmed, out host, out port)) {
                var addr = new GLib.InetAddress.from_string (host);
                string canonical_host;
                bool is_ipv6 = false;
                if (addr != null) {
                    canonical_host = addr.to_string ().down ();
                    is_ipv6 = (addr.get_family () == GLib.SocketFamily.IPV6);
                } else {
                    canonical_host = host.has_suffix (".")
                        ? host.substring (0, host.length - 1).down ()
                        : host.down ();
                }
                if (port > 0 && port != 53) {
                    return is_ipv6 ? @"[$(canonical_host)]:$port" : @"$(canonical_host):$port";
                }
                return canonical_host;
            }

            if (trimmed.has_suffix (".")) {
                trimmed = trimmed.substring (0, trimmed.length - 1);
            }
            return trimmed.down ();
        }

        public static bool is_duplicate_server (string candidate, Gee.List<string> existing_servers) {
            string normalized_candidate = normalize_server (candidate);
            foreach (var existing in existing_servers) {
                if (normalize_server (existing) == normalized_candidate) {
                    return true;
                }
            }
            return false;
        }

        public void set_servers (Gee.ArrayList<string> servers) {
            dns_servers.clear ();
            dns_servers.add_all (servers);
        }

        public Gee.ArrayList<string> get_servers () {
            var copy = new Gee.ArrayList<string> ();
            copy.add_all (dns_servers);
            return copy;
        }

        public async ComparisonResult? compare_servers (string domain, RecordType record_type,
                                                        bool reverse_lookup = false,
                                                        bool trace_path = false,
                                                        bool short_output = false,
                                                        Cancellable? cancellable = null) {
            if (dns_servers.size == 0) {
                comparison_error ("No DNS servers configured for comparison");
                return null;
            }

            if (dns_query == null) {
                dns_query = new DnsQuery ();
            }

            var comparison = new ComparisonResult (domain, record_type);
            var snapshot_servers = get_servers ();
            int total = snapshot_servers.size;
            var ordered_results = new QueryResult?[total];
            uint completed = 0;
            int pending = total;

            comparison_progress (0, (uint) total);

            SourceFunc resume = compare_servers.callback;
            for (int i = 0; i < total; i++) {
                int idx = i;
                var server = snapshot_servers[i];
                dns_query.perform_query.begin (
                    domain,
                    record_type,
                    server,
                    reverse_lookup,
                    trace_path,
                    short_output,
                    false,
                    cancellable,
                    (obj, res) => {
                        ordered_results[idx] = dns_query.perform_query.end (res);
                        completed++;
                        if (cancellable == null || !cancellable.is_cancelled ()) {
                            comparison_progress (completed, (uint) total);
                        }
                        pending--;
                        if (pending == 0) {
                            Idle.add ((owned) resume);
                        }
                    }
                );
            }

            if (pending > 0) {
                yield;
            }

            if (cancellable != null && cancellable.is_cancelled ()) {
                return null;
            }

            for (int i = 0; i < total; i++) {
                if (ordered_results[i] != null) {
                    comparison.add_result (ordered_results[i]);
                }
            }

            comparison_completed (comparison);
            return comparison;
        }
    }
}
