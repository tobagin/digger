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
    public enum DnssecStatus {
        UNKNOWN,
        SECURE,
        INSECURE,
        BOGUS,
        INDETERMINATE;

        public string to_string () {
            switch (this) {
                case UNKNOWN: return "Unknown";
                case SECURE: return "Secure";
                case INSECURE: return "Insecure";
                case BOGUS: return "Bogus";
                case INDETERMINATE: return "Indeterminate";
                default: return "Unknown";
            }
        }

        public string get_icon_name () {
            switch (this) {
                case SECURE: return "security-high-symbolic";
                case INSECURE: return "security-low-symbolic";
                case BOGUS: return "dialog-error-symbolic";
                case INDETERMINATE: return "dialog-question-symbolic";
                default: return "dialog-information-symbolic";
            }
        }
    }

    public class DnssecValidationResult : Object {
        public DnssecStatus status { get; set; default = DnssecStatus.UNKNOWN; }
        public bool has_dnskey { get; set; default = false; }
        public bool has_ds { get; set; default = false; }
        public bool has_rrsig { get; set; default = false; }
        public bool ad_flag_set { get; set; default = false; }
        public Gee.ArrayList<string> chain_of_trust { get; set; }

        public DnssecValidationResult () {
            chain_of_trust = new Gee.ArrayList<string> ();
        }

        public bool is_dnssec_enabled () {
            return has_dnskey || has_ds || has_rrsig;
        }

        public string get_summary () {
            if (!is_dnssec_enabled ()) {
                return "DNSSEC: Not enabled";
            }
            return @"DNSSEC: $(status.to_string ())";
        }
    }

    public class DnssecChainLink : Object {
        public string zone { get; set; }
        public bool has_dnskey { get; set; }
        public bool has_ds { get; set; }
        public bool is_apex { get; set; }  // full queried domain (leaf of the chain)

        public DnssecChainLink (string zone) {
            this.zone = zone;
        }

        // A link is trusted when the zone is signed (DNSKEY) and the parent
        // vouches for it (DS) — except the root/TLD apex where DS lives above.
        public bool is_secure () {
            return has_dnskey && has_ds;
        }

        public string status_label () {
            if (is_secure ()) return "Signed & delegated";
            if (has_dnskey && !has_ds) return "Signed, no delegation (DS)";
            if (!has_dnskey && has_ds) return "Delegation present, zone unsigned";
            return "Unsigned";
        }

        public string icon_name () {
            if (is_secure ()) return "security-high-symbolic";
            if (has_dnskey || has_ds) return "security-low-symbolic";
            return "security-medium-symbolic";
        }
    }

    public class DnssecValidator : Object {
        private DnsQuery dns_query;

        public DnssecValidator () {
            dns_query = new DnsQuery ();
        }

        // Builds the chain of trust from the TLD down to the full domain,
        // querying DNSKEY (zone signed?) and DS (parent delegation?) per level.
        public async Gee.List<DnssecChainLink> validate_chain (string domain, string? dns_server = null) {
            var links = new Gee.ArrayList<DnssecChainLink> ();
            string trimmed = domain.strip ();
            if (trimmed.has_suffix (".")) {
                trimmed = trimmed.substring (0, trimmed.length - 1);
            }
            var labels = trimmed.split (".");
            if (labels.length == 0 || trimmed.length == 0) {
                return links;
            }

            // Progressive suffixes: "com", "example.com", "www.example.com".
            for (int i = labels.length - 1; i >= 0; i--) {
                var slice = labels[i:labels.length];
                string zone = string.joinv (".", slice);
                var link = new DnssecChainLink (zone);
                link.is_apex = (i == 0);

                var dnskey = yield dns_query.perform_query (zone, RecordType.DNSKEY, dns_server);
                if (dnskey != null && dnskey.status == QueryStatus.SUCCESS) {
                    link.has_dnskey = dnskey.answer_section.size > 0;
                }

                var ds = yield dns_query.perform_query (zone, RecordType.DS, dns_server);
                if (ds != null && ds.status == QueryStatus.SUCCESS) {
                    link.has_ds = ds.answer_section.size > 0;
                }

                links.add (link);
            }

            return links;
        }

        public async DnssecValidationResult validate_domain (string domain, string? dns_server = null) {
            var result = new DnssecValidationResult ();

            var dnskey_result = yield dns_query.perform_query (
                domain,
                RecordType.DNSKEY,
                dns_server,
                false,
                false,
                false,
                true
            );

            bool saw_chain_servfail = false;
            if (dnskey_result != null) {
                if (dnskey_result.status == QueryStatus.SERVFAIL) {
                    saw_chain_servfail = true;
                } else if (dnskey_result.status == QueryStatus.SUCCESS) {
                    foreach (var rec in dnskey_result.answer_section) {
                        if (rec.record_type == RecordType.DNSKEY) {
                            result.has_dnskey = true;
                        } else if (rec.record_type == RecordType.RRSIG) {
                            result.has_rrsig = true;
                        }
                    }
                    if (dnskey_result.dnssec_ad_flag) {
                        result.ad_flag_set = true;
                    }
                    if (result.has_dnskey) {
                        result.chain_of_trust.add (@"DNSKEY records found for $domain");
                    }
                }
            }

            var ds_result = yield dns_query.perform_query (
                domain,
                RecordType.DS,
                dns_server,
                false,
                false,
                false,
                true
            );

            if (ds_result != null) {
                if (ds_result.status == QueryStatus.SERVFAIL) {
                    saw_chain_servfail = true;
                } else if (ds_result.status == QueryStatus.SUCCESS) {
                    foreach (var rec in ds_result.answer_section) {
                        if (rec.record_type == RecordType.DS) {
                            result.has_ds = true;
                        } else if (rec.record_type == RecordType.RRSIG) {
                            result.has_rrsig = true;
                        }
                    }
                    if (ds_result.dnssec_ad_flag) {
                        result.ad_flag_set = true;
                    }
                    if (result.has_ds) {
                        result.chain_of_trust.add (@"DS records found for $domain");
                    }
                }
            }

            if (!result.has_rrsig) {
                var rrsig_result = yield dns_query.perform_query (
                    domain,
                    RecordType.RRSIG,
                    dns_server,
                    false,
                    false,
                    false,
                    true
                );

                if (rrsig_result != null && rrsig_result.status == QueryStatus.SUCCESS) {
                    foreach (var rec in rrsig_result.answer_section) {
                        if (rec.record_type == RecordType.RRSIG) {
                            result.has_rrsig = true;
                        }
                    }
                    if (rrsig_result.dnssec_ad_flag) {
                        result.ad_flag_set = true;
                    }
                }
            }

            if (result.has_rrsig) {
                result.chain_of_trust.add (@"RRSIG signatures found for $domain");
            }

            if (result.ad_flag_set) {
                result.chain_of_trust.add ("Resolver set AD (Authenticated Data) flag");
            }

            if (saw_chain_servfail) {
                result.status = DnssecStatus.BOGUS;
                result.chain_of_trust.add ("DNSSEC validation: BOGUS (resolver returned SERVFAIL validating DNSKEY/DS)");
            } else if (result.ad_flag_set && (result.has_dnskey || result.has_ds || result.has_rrsig)) {
                result.status = DnssecStatus.SECURE;
                result.chain_of_trust.add ("DNSSEC validation: SECURE (authenticated by resolver)");
            } else if (result.has_dnskey && result.has_ds && result.has_rrsig) {
                result.status = DnssecStatus.SECURE;
                result.chain_of_trust.add ("DNSSEC validation: SECURE");
            } else if (result.has_dnskey || result.has_ds || result.has_rrsig) {
                result.status = DnssecStatus.INDETERMINATE;
                result.chain_of_trust.add ("DNSSEC validation: INDETERMINATE (incomplete chain)");
            } else {
                result.status = DnssecStatus.INSECURE;
                result.chain_of_trust.add ("DNSSEC validation: INSECURE (no DNSSEC records)");
            }

            return result;
        }
    }
}
