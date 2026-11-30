/*
 * digger-vala - DNS lookup tool with GTK interface
 * Copyright (C) 2024-2026 Thiago Fernandes
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */

namespace Digger.ValidationUtils {
    /**
     * Validates if a string is a valid IPv4 address
     *
     * @param input The string to validate
     * @return true if valid IPv4 address, false otherwise
     */
    public bool is_valid_ipv4 (string input) {
        if (input == null || input.length == 0) {
            return false;
        }

        var address = new GLib.InetAddress.from_string (input);
        return address != null && address.get_family () == GLib.SocketFamily.IPV4;
    }

    /**
     * Validates if a string is a valid IPv6 address
     * Supports full and compressed formats
     *
     * @param input The string to validate
     * @return true if valid IPv6 address, false otherwise
     */
    public bool is_valid_ipv6 (string input) {
        if (input == null || input.length == 0) {
            return false;
        }

        var address = new GLib.InetAddress.from_string (input);
        return address != null && address.get_family () == GLib.SocketFamily.IPV6;
    }

    /**
     * Validates if a string is a valid hostname per RFC 1123
     *
     * Requirements:
     * - Labels separated by dots
     * - Each label 1-63 characters
     * - Labels start and end with alphanumeric
     * - Labels can contain hyphens in the middle
     * - Total length <= 253 characters
     *
     * @param input The string to validate
     * @return true if valid hostname, false otherwise
     */
    public bool is_valid_hostname (string input) {
        if (input == null || input.length == 0 || input.length > Constants.MAX_DOMAIN_LENGTH) {
            return false;
        }

        // Remove trailing dot if present (allowed in FQDN)
        string hostname = input;
        if (hostname.has_suffix (".")) {
            hostname = hostname.substring (0, hostname.length - 1);
        }

        // Each label must be 1-63 characters
        foreach (string label in hostname.split (".")) {
            if (label.length == 0 || label.length > Constants.MAX_LABEL_LENGTH) {
                return false;
            }
        }

        // Labels are alphanumeric, may contain interior hyphens, dot-separated
        return Regex.match_simple (
            "^[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?(\\.[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?)*$",
            hostname);
    }

    /**
     * Parses a DNS server endpoint into host and optional port (0 if omitted).
     * Accepts:
     * - IPv4 (`10.0.0.53`, `10.0.0.53:5353`, `10.0.0.53#5353`)
     * - IPv6 (`::1`, `2001:4860:4860::8888`, `[::1]:5353`, `[2001:4860:4860::8888]#5353`)
     * - Hostname (`dns.corp.local`, `dns.corp.local:5353`, `dns.corp.local#5353`)
     *
     * @param input The raw server input
     * @param host Output validated host (without brackets or port)
     * @param port Output port (1-65535), or 0 if no port was specified
     * @return true if valid DNS server endpoint, false otherwise
     */
    public bool parse_dns_server_endpoint (string input, out string host, out int port) {
        host = "";
        port = 0;

        if (input == null) {
            return false;
        }

        string trimmed = input.strip ();
        if (trimmed.length == 0) {
            return false;
        }

        string candidate_host = trimmed;
        string? port_str = null;

        if (trimmed.has_prefix ("[")) {
            int close_idx = trimmed.index_of ("]");
            if (close_idx <= 1) {
                return false;
            }
            candidate_host = trimmed.substring (1, close_idx - 1);
            string rest = trimmed.substring (close_idx + 1);
            if (rest.length > 0) {
                if ((rest.has_prefix (":") || rest.has_prefix ("#")) && rest.length > 1) {
                    port_str = rest.substring (1);
                } else {
                    return false;
                }
            }
            if (!is_valid_ipv6 (candidate_host)) {
                return false;
            }
        } else if (is_valid_ipv6 (trimmed)) {
            candidate_host = trimmed;
        } else {
            int hash_idx = trimmed.last_index_of ("#");
            int colon_idx = trimmed.last_index_of (":");
            int sep_idx = -1;
            if (hash_idx > 0 && colon_idx < 0) {
                sep_idx = hash_idx;
            } else if (colon_idx > 0 && trimmed.index_of (":") == colon_idx && hash_idx < 0) {
                sep_idx = colon_idx;
            } else if (hash_idx > 0 && is_valid_ipv6 (trimmed.substring (0, hash_idx))) {
                sep_idx = hash_idx;
            }

            if (sep_idx > 0) {
                candidate_host = trimmed.substring (0, sep_idx);
                port_str = trimmed.substring (sep_idx + 1);
            }

            if (!is_valid_ipv4 (candidate_host) &&
                !is_valid_ipv6 (candidate_host) &&
                !is_valid_hostname (candidate_host)) {
                return false;
            }
        }

        if (port_str != null) {
            if (port_str.length == 0 || port_str.length > 5) {
                return false;
            }
            for (int i = 0; i < port_str.length; i++) {
                if (!port_str[i].isdigit ()) {
                    return false;
                }
            }
            int parsed_port = int.parse (port_str);
            if (parsed_port < 1 || parsed_port > 65535) {
                return false;
            }
            port = parsed_port;
        }

        host = candidate_host;
        return true;
    }

    /**
     * Validates if a string is a valid DNS server address
     * Accepts IPv4, IPv6, or hostname, with an optional :port or #port suffix
     *
     * @param server The DNS server address to validate
     * @return true if valid DNS server address, false otherwise
     */
    public bool validate_dns_server (string server) {
        string host;
        int port;
        return parse_dns_server_endpoint (server, out host, out port);
    }

    /**
     * Strips URL components (scheme, path) from an input string,
     * returning just the host part. Non-URL input is returned trimmed.
     *
     * @param input The string to strip
     * @return the host portion of a URL, or the trimmed input
     */
    public string strip_url (string input) {
        string domain = input.strip ();

        if (domain.has_prefix ("http://") || domain.has_prefix ("https://")) {
            try {
                var uri = GLib.Uri.parse (domain, GLib.UriFlags.NONE);
                if (uri.get_host () != null) {
                    domain = uri.get_host ();
                }
            } catch (Error e) {
                // Fallback to manual stripping if Uri parsing fails
                int schema_end = domain.index_of ("://");
                if (schema_end != -1) {
                    domain = domain.substring (schema_end + 3);
                }
                int path_start = domain.index_of ("/");
                if (path_start != -1) {
                    domain = domain.substring (0, path_start);
                }
            }
        }

        return domain;
    }

    /**
     * Validates if a URL uses HTTPS protocol
     *
     * @param url The URL to validate
     * @return true if HTTPS, false otherwise
     */
    public bool is_https_url (string url) {
        if (url == null || url.length == 0) {
            return false;
        }

        string trimmed = url.strip ().down ();
        return trimmed.has_prefix ("https://");
    }

    /**
     * Sanitizes error messages for user display (SEC-009)
     * Removes sensitive information like file paths and system details
     *
     * @param error_message The original error message
     * @return Sanitized error message suitable for user display
     */
    public string sanitize_error_message (string error_message) {
        if (error_message == null || error_message.length == 0) {
            return "An error occurred";
        }

        string sanitized = error_message;

        // Remove file paths (common patterns)
        try {
            // Remove absolute paths starting with /
            var regex = new Regex ("/[a-zA-Z0-9/_.-]+");
            sanitized = regex.replace (sanitized, -1, 0, "[path]");

            // Remove Windows-style paths
            regex = new Regex ("[A-Z]:\\\\[a-zA-Z0-9\\\\._-]+");
            sanitized = regex.replace (sanitized, -1, 0, "[path]");

            // Remove home directory references
            sanitized = sanitized.replace (Environment.get_home_dir (), "[home]");
            sanitized = sanitized.replace ("~", "[home]");

            // Remove specific technical details
            sanitized = sanitized.replace ("GLib.", "");
            sanitized = sanitized.replace ("IOError.", "");
            sanitized = sanitized.replace ("FileError.", "");

        } catch (RegexError e) {
            // If regex fails, return generic message
            return "An error occurred. Check logs for details.";
        }

        // If message is now too short or generic, provide better context
        if (sanitized.length < 10) {
            return "Operation failed. Please try again.";
        }

        return sanitized;
    }

    /**
     * Copy a GLib.Bytes buffer into a string. Bytes from a pipe or HTTP body
     * carry no trailing NUL, so a bare (string) cast reads past the buffer.
     */
    public static string bytes_to_string (Bytes? bytes) {
        if (bytes == null || bytes.get_size () == 0) {
            return "";
        }
        size_t size = bytes.get_size ();
        var buf = new uint8[size + 1];
        Memory.copy (buf, bytes.get_data (), size);
        buf[size] = 0;
        return (string) (owned) buf;
    }
}
