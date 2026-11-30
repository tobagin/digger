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
    public class DnsQuery : Object {
        private const string DIG_COMMAND = "dig";

        private GLib.Settings settings;

        public signal void query_completed (QueryResult result);
        public signal void query_failed (string error_message);

        public DnsQuery () {
            settings = new GLib.Settings (Config.APP_ID);
        }

        public async QueryResult? perform_query (string domain, RecordType record_type, 
                                                string? dns_server = null,
                                                bool reverse_lookup = false,
                                                bool trace_path = false,
                                                bool short_output = false,
                                                bool request_dnssec = false,
                                                Cancellable? cancellable = null) {
            
            // Reverse lookups must be validated as an IP address; otherwise a
            // value like "-f/etc/passwd" would reach dig's argv as a flag.
            bool input_valid = reverse_lookup
                ? (ValidationUtils.is_valid_ipv4 (domain) || ValidationUtils.is_valid_ipv6 (domain))
                : is_valid_domain (domain);
            if (!input_valid) {
                var result = new QueryResult ();
                result.domain = domain;
                result.query_type = record_type;
                result.status = QueryStatus.INVALID_DOMAIN;
                query_failed (reverse_lookup ? "Invalid IP address format" : "Invalid domain format");
                return result;
            }

            // Validate custom DNS server if provided so flag-like or malformed values never reach dig
            string? sanitized_server = (dns_server != null && dns_server.strip ().length > 0)
                ? dns_server.strip ()
                : null;
            if (sanitized_server != null && !ValidationUtils.validate_dns_server (sanitized_server)) {
                var result = new QueryResult ();
                result.domain = domain;
                result.query_type = record_type;
                result.dns_server = sanitized_server;
                result.status = QueryStatus.NETWORK_ERROR;
                query_failed ("Invalid DNS server address");
                return result;
            }

            // Check if dig command exists
            if (!is_dig_available ()) {
                var result = new QueryResult ();
                result.domain = domain;
                result.query_type = record_type;
                result.status = QueryStatus.NO_DIG_COMMAND;
                query_failed ("dig command not found. Please install dnsutils package.");
                return result;
            }

            var result = new QueryResult ();
            result.domain = domain;
            result.query_type = record_type;
            result.dns_server = sanitized_server ?? "System default";
            result.reverse_lookup = reverse_lookup;
            result.trace_path = trace_path;
            result.short_output = short_output;
            result.request_dnssec = request_dnssec;

            var timer = new Timer ();
            timer.start ();

            try {
                // Ensure we use the Punycode version for the actual command execution
                string domain_for_command = domain;
                string? ascii_domain = GLib.Hostname.to_ascii (domain);
                if (ascii_domain != null) {
                    domain_for_command = ascii_domain;
                    // Log if conversion happened
                    if (domain != ascii_domain) {
                        message ("Converted IDN '%s' to '%s' for query", domain, ascii_domain);
                    }
                }

                var timeout_seconds = (settings != null) ? settings.get_int ("query-timeout") : 10;
                string[] command_args = build_dig_command (domain_for_command, record_type, sanitized_server,
                                                         reverse_lookup, trace_path, short_output, request_dnssec,
                                                         timeout_seconds);
                
                string standard_output;
                string standard_error;
                int exit_status;

                bool success = yield run_command_async (command_args, cancellable, out standard_output, 
                                                      out standard_error, out exit_status);

                if (cancellable != null && cancellable.is_cancelled ()) {
                    timer.stop ();
                    return null;
                }

                timer.stop ();
                result.query_time_ms = timer.elapsed () * 1000;
                result.raw_output = standard_output;

                if (!success) {
                    result.status = QueryStatus.NETWORK_ERROR;
                    // SEC-009: Log full error, but send sanitized message to signal
                    critical ("Command execution failed: %s", standard_error);
                    query_failed ("Query execution failed. Please check your network connection.");
                    return result;
                }

                if (exit_status != 0) {
                    result.status = parse_dig_error (standard_output, standard_error);
                    if (result.status == QueryStatus.SUCCESS) {
                        result.status = QueryStatus.SERVFAIL; // Fallback
                    }
                    // SEC-009: Log full error details
                    critical ("Query failed with exit code %d: %s", exit_status, standard_error);
                    query_failed ("DNS query failed. The domain may not exist or the server is unreachable.");
                    return result;
                }

                // Parse dig output
                parse_dig_output (standard_output, result);
                query_completed (result);
                return result;

            } catch (IOError.CANCELLED e) {
                timer.stop ();
                return null;
            } catch (Error e) {
                timer.stop ();
                result.query_time_ms = timer.elapsed () * 1000;
                result.status = QueryStatus.NETWORK_ERROR;
                // SEC-009: Log full error, send sanitized message
                critical ("Error executing query for %s: %s", domain, e.message);
                query_failed ("DNS query failed. Please check your input and try again.");
                return result;
            }
        }

        // internal + static so the tests can check the argv without a GSettings schema
        internal static string[] build_dig_command (string domain, RecordType record_type, string? dns_server,
                                          bool reverse_lookup, bool trace_path, bool short_output, bool request_dnssec,
                                          int timeout_seconds) {
            // Plain array, not Gee: Gee's to_array () isn't NULL-terminated, which Subprocess.newv needs
            string[] args = {};
            args += DIG_COMMAND;

            // Add DNS server (and optional port) if specified
            if (dns_server != null && dns_server.strip ().length > 0) {
                string server_host;
                int server_port;
                if (ValidationUtils.parse_dns_server_endpoint (dns_server, out server_host, out server_port)) {
                    args += @"@$server_host";
                    if (server_port > 0) {
                        args += "-p";
                        args += server_port.to_string ();
                    }
                } else {
                    args += @"@$(dns_server.strip ())";
                }
            }

            // Add domain
            args += domain;

            // Add record type
            if (!reverse_lookup) {
                args += record_type.to_string ();
            }

            // Add options
            if (reverse_lookup) {
                args += "-x";
            }

            if (trace_path) {
                args += "+trace";
            }

            if (short_output) {
                args += "+short";
            }

            if (request_dnssec) {
                args += "+dnssec";
                args += "+nocrypto";
            }

            args += @"+time=$timeout_seconds";

            return args;
        }

        private async bool run_command_async (string[] command_args, Cancellable? cancellable,
                                            out string standard_output,
                                            out string standard_error, out int exit_status) throws Error {
            standard_output = "";
            standard_error = "";
            exit_status = -1;

            Subprocess process = new Subprocess.newv (command_args, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);

            ulong cancel_id = 0;
            if (cancellable != null) {
                cancel_id = cancellable.connect (() => {
                    process.force_exit ();
                });
            }

            try {
                Bytes stdout_bytes, stderr_bytes;
                yield process.communicate_async (null, cancellable, out stdout_bytes, out stderr_bytes);
                standard_output = ValidationUtils.bytes_to_string (stdout_bytes);
                standard_error = ValidationUtils.bytes_to_string (stderr_bytes);
                exit_status = process.get_exit_status ();
                return true;
            } finally {
                if (cancellable != null && cancel_id != 0) {
                    cancellable.disconnect (cancel_id);
                }
            }
        }

        internal static void parse_dig_output (string output, QueryResult result) {
            result.status = QueryStatus.SUCCESS;
            
            if (result.short_output) {
                parse_short_output (output, result);
                return;
            }

            var lines = output.split ("\n");
            ParseSection current_section = ParseSection.NONE;
            bool has_section_headers = output.contains ("ANSWER SECTION") || 
                                      output.contains ("AUTHORITY SECTION") || 
                                      output.contains ("ADDITIONAL SECTION");

            foreach (string line in lines) {
                string trimmed_line = line.strip ();
                
                if (trimmed_line.length == 0) {
                    continue;
                }

                // Parse header status (e.g., "status: NXDOMAIN")
                if (trimmed_line.has_prefix (";;") && trimmed_line.contains ("->>HEADER<<-")) {
                    parse_header_status (trimmed_line, result);
                    continue;
                }

                // Parse DNS response flags (e.g., ";; flags: qr rd ra ad; QUERY: 1...")
                if (trimmed_line.has_prefix (";;") && trimmed_line.contains ("flags:")) {
                    parse_header_flags (trimmed_line, result);
                    continue;
                }

                // Parse responding server (e.g., ";; SERVER: 127.0.0.53#53(127.0.0.53)")
                if (trimmed_line.has_prefix (";;") && trimmed_line.contains ("SERVER:")) {
                    parse_responding_server (trimmed_line, result);
                    continue;
                }

                // Handle query time and other stats
                if (trimmed_line.has_prefix (";;") && trimmed_line.contains ("Query time:")) {
                    parse_query_time (trimmed_line, result);
                    continue;
                }

                if (has_section_headers) {
                    // Check for section headers first (before skipping comments)
                    if (trimmed_line.contains ("ANSWER SECTION")) {
                        current_section = ParseSection.ANSWER;
                        continue;
                    } else if (trimmed_line.contains ("AUTHORITY SECTION")) {
                        current_section = ParseSection.AUTHORITY;
                        continue;
                    } else if (trimmed_line.contains ("ADDITIONAL SECTION")) {
                        current_section = ParseSection.ADDITIONAL;
                        continue;
                    }
                    
                    // Skip other comment lines when we have section headers
                    if (trimmed_line.has_prefix (";")) {
                        continue;
                    }
                } else {
                    // Without section headers, assume all DNS records are answers
                    // unless they contain stats info
                    if (trimmed_line.has_prefix (";")) {
                        continue; // Skip comment / stats lines
                    }
                    current_section = ParseSection.ANSWER;
                }

                // Parse DNS records
                var record = parse_dns_record_line (trimmed_line);
                if (record != null) {
                    switch (current_section) {
                        case ParseSection.ANSWER:
                            result.answer_section.add (record);
                            break;
                        case ParseSection.AUTHORITY:
                            result.authority_section.add (record);
                            break;
                        case ParseSection.ADDITIONAL:
                            result.additional_section.add (record);
                            break;
                        case ParseSection.NONE:
                            // Default section - add to answer
                            result.answer_section.add (record);
                            break;
                    }
                }
            }
        }

        private static void parse_short_output (string output, QueryResult result) {
            var lines = output.split ("\n");
            foreach (string line in lines) {
                string trimmed_line = line.strip ();
                if (trimmed_line.length > 0) {
                    var record = new DnsRecord (result.domain, result.query_type, 0, trimmed_line);
                    result.answer_section.add (record);
                }
            }
        }

        internal static DnsRecord? parse_dns_record_line (string line) {
            // Scan the first 4 whitespace-separated tokens (name, TTL, class, type)
            // and keep the remainder intact so quoted TXT records preserve internal spaces.
            string[] header_tokens = new string[4];
            int token_count = 0;
            int pos = 0;
            int len = line.length;

            while (pos < len && token_count < 4) {
                while (pos < len && (line[pos] == ' ' || line[pos] == '\t')) {
                    pos++;
                }
                if (pos >= len) {
                    break;
                }
                int start = pos;
                while (pos < len && line[pos] != ' ' && line[pos] != '\t') {
                    pos++;
                }
                header_tokens[token_count] = line.substring (start, pos - start);
                token_count++;
            }

            while (pos < len && (line[pos] == ' ' || line[pos] == '\t')) {
                pos++;
            }

            string raw_value = (pos < len) ? line.substring (pos).strip () : "";

            // SEC-004: Enhanced bounds checking - minimum 5 fields expected:
            // name, TTL, class (IN), type, value
            if (token_count < 4 || raw_value.length == 0) {
                if (token_count > 0) {
                    warning ("Skipping malformed DNS record line (insufficient fields): %s", line);
                }
                return null;
            }

            string name = header_tokens[0];
            string ttl_str = header_tokens[1];
            // header_tokens[2] is typically class (IN, CH, etc.) - skip it
            string type_str = header_tokens[3];

            int ttl = int.parse (ttl_str);
            RecordType record_type = RecordType.from_string (type_str);

            string value = raw_value;
            int priority = -1;

            // SEC-004: Handle MX records specially for priority with bounds checking
            if (record_type == RecordType.MX) {
                int sp = 0;
                while (sp < raw_value.length && raw_value[sp] != ' ' && raw_value[sp] != '\t') {
                    sp++;
                }
                if (sp == 0 || sp >= raw_value.length) {
                    warning ("Skipping malformed MX record (missing hostname): %s", line);
                    return null;
                }
                priority = int.parse (raw_value.substring (0, sp));
                value = raw_value.substring (sp).strip ();
                if (value.length == 0) {
                    warning ("Skipping malformed MX record (missing hostname): %s", line);
                    return null;
                }
            }

            var record = new DnsRecord (name, record_type, ttl, value, priority);

            // Parse RRSIG specific fields
            if (record_type == RecordType.RRSIG) {
                var value_parts = new Gee.ArrayList<string> ();
                foreach (string part in raw_value.split_set (" \t")) {
                    string t = part.strip ();
                    if (t.length > 0) {
                        value_parts.add (t);
                    }
                }
                if (value_parts.size >= 8) {
                    record.rrsig_type_covered = value_parts[0];
                    record.rrsig_algorithm = value_parts[1];
                    record.rrsig_expiration = value_parts[4];
                    record.rrsig_key_tag = value_parts[6];
                }
            }

            return record;
        }

        private static void parse_header_status (string line, QueryResult result) {
            // Example: ";; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 49919"
            if (line.contains ("status:")) {
                var parts = line.split ("status:");
                if (parts.length >= 2) {
                    var status_part = parts[1].strip ();
                    var status_components = status_part.split (",");
                    if (status_components.length >= 1) {
                        string status = status_components[0].strip ().down ();
                        
                        switch (status) {
                            case "nxdomain":
                                result.status = QueryStatus.NXDOMAIN;
                                break;
                            case "servfail":
                                result.status = QueryStatus.SERVFAIL;
                                break;
                            case "noerror":
                                result.status = QueryStatus.SUCCESS;
                                break;
                            case "refused":
                                result.status = QueryStatus.REFUSED;
                                break;
                            case "formerr":
                                result.status = QueryStatus.NETWORK_ERROR;
                                break;
                            case "notimpl":
                                result.status = QueryStatus.NETWORK_ERROR;
                                break;
                            default:
                                // Keep existing status if unknown
                                break;
                        }
                    }
                }
            }
        }

        private static void parse_header_flags (string line, QueryResult result) {
            // Example: ";; flags: qr rd ra ad; QUERY: 1, ANSWER: 2, AUTHORITY: 0, ADDITIONAL: 1"
            int idx = line.index_of ("flags:");
            if (idx < 0) {
                return;
            }
            string after = line.substring (idx + 6);
            int semi = after.index_of (";");
            string flag_segment = (semi >= 0) ? after.substring (0, semi) : after;
            foreach (string token in flag_segment.split_set (" \t")) {
                string flag = token.strip ().down ();
                switch (flag) {
                    case "ad":
                        result.dnssec_ad_flag = true;
                        break;
                    case "aa":
                        result.is_authoritative = true;
                        break;
                    case "tc":
                        result.is_truncated = true;
                        break;
                }
            }
        }

        private static void parse_responding_server (string line, QueryResult result) {
            // Example: ";; SERVER: 127.0.0.53#53(127.0.0.53) (UDP)"
            int idx = line.index_of ("SERVER:");
            if (idx < 0) {
                return;
            }
            string after = line.substring (idx + 7).strip ();
            if (after.length == 0) {
                return;
            }
            // Strip parenthesized details / transport suffix, keeping address#port (or address if #53)
            int paren = after.index_of ("(");
            string server_token = (paren >= 0) ? after.substring (0, paren).strip () : after.split (" ")[0].strip ();
            if (server_token.has_suffix ("#53")) {
                server_token = server_token.substring (0, server_token.length - 3);
            }
            if (server_token.length > 0) {
                result.responding_server = server_token;
            }
        }

        private static void parse_query_time (string line, QueryResult result) {
            // Example: ";; Query time: 23 msec"
            var parts = line.split (":");
            if (parts.length >= 2) {
                var time_part = parts[1].strip ();
                var time_parts = time_part.split (" ");
                if (time_parts.length >= 1) {
                    result.query_time_ms = double.parse (time_parts[0]);
                }
            }
        }

        internal static QueryStatus parse_dig_error (string stdout, string stderr) {
            string combined = stdout + " " + stderr;
            string lower_combined = combined.down ();

            if (lower_combined.contains ("nxdomain")) {
                return QueryStatus.NXDOMAIN;
            } else if (lower_combined.contains ("servfail")) {
                return QueryStatus.SERVFAIL;
            } else if (lower_combined.contains ("refused")) {
                return QueryStatus.REFUSED;
            } else if (lower_combined.contains ("timeout") || lower_combined.contains ("timed out")) {
                return QueryStatus.TIMEOUT;
            } else {
                return QueryStatus.NETWORK_ERROR;
            }
        }

        private bool is_dig_available () {
            return GLib.Environment.find_program_in_path (DIG_COMMAND) != null;
        }

        internal static bool is_valid_domain (string domain) {
            // SEC-003: Simplified validation relying on GLib's IDN conversion
            // This ensures robust support for IDNs while blocking command injection
            
            if (domain.length == 0) return false;

            // Allow valid IPv6 literals directly
            if (domain.contains (":")) {
                return ValidationUtils.is_valid_ipv6 (domain);
            }

            // Convert to ASCII (Punycode) for validation
            // This handles IDN and basic length checks implicit in the conversion
            string? ascii_domain = GLib.Hostname.to_ascii (domain);
            if (ascii_domain == null) {
                message ("Rejected domain '%s': GLib.Hostname.to_ascii failed", domain);
                return false;
            }

            // Prevent command injection (dig flags start with -)
            if (ascii_domain.has_prefix ("-")) {
                return false;
            }

            // Basic character set check to be safe (alphanumeric, hyphen, dot, underscore)
            // We use the converted ASCII domain for this check
            return Regex.match_simple ("^[a-zA-Z0-9._-]+$", ascii_domain);
        }

        private enum ParseSection {
            NONE,
            ANSWER,
            AUTHORITY,
            ADDITIONAL
        }
    }
}
