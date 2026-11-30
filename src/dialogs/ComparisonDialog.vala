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
#if DEVELOPMENT
    [GtkTemplate (ui = "/io/github/tobagin/digger/Devel/comparison-dialog.ui")]
#else
    [GtkTemplate (ui = "/io/github/tobagin/digger/comparison-dialog.ui")]
#endif
    public class ComparisonDialog : Adw.Dialog {
        private const string CUSTOM_SERVERS_KEY = "custom-comparison-servers";
        private const string[] PRESET_SERVERS = {
            "8.8.8.8",
            "1.1.1.1",
            "9.9.9.9",
            "208.67.222.222"
        };

        private class CustomServerItem : Object {
            public string address { get; construct; }
            public Adw.ActionRow row { get; construct; }
            public Gtk.Switch toggle_switch { get; construct; }

            public CustomServerItem (string address, Adw.ActionRow row, Gtk.Switch toggle_switch) {
                Object (address: address, row: row, toggle_switch: toggle_switch);
            }
        }

        // View stack and navigation
        [GtkChild] private unowned Adw.ViewStack view_stack;
        [GtkChild] private unowned Gtk.Button back_button;
        [GtkChild] private unowned Gtk.Button new_comparison_button;

        // Configuration page widgets
        [GtkChild] private unowned Gtk.Button compare_button;
        [GtkChild] private unowned Gtk.Entry domain_entry;
        [GtkChild] private unowned Gtk.DropDown record_type_dropdown;
        [GtkChild] private unowned Gtk.Switch google_switch;
        [GtkChild] private unowned Gtk.Switch cloudflare_switch;
        [GtkChild] private unowned Gtk.Switch quad9_switch;
        [GtkChild] private unowned Gtk.Switch opendns_switch;
        [GtkChild] private unowned Gtk.Switch system_switch;
        [GtkChild] private unowned Adw.PreferencesGroup custom_servers_group;
        [GtkChild] private unowned Adw.EntryRow custom_server_entry;
        [GtkChild] private unowned Gtk.Button add_custom_server_button;
        [GtkChild] private unowned Gtk.Label custom_server_error_label;

        // Results page widgets
        [GtkChild] private unowned Gtk.ProgressBar progress_bar;
        [GtkChild] private unowned Gtk.Box results_box;
        [GtkChild] private unowned Gtk.Label domain_label;
        [GtkChild] private unowned Adw.PreferencesGroup stats_group;
        [GtkChild] private unowned Adw.PreferencesGroup discrepancy_group;
        [GtkChild] private unowned Adw.PreferencesGroup results_group;
        [GtkChild] private unowned Gtk.FlowBox results_container;
        [GtkChild] private unowned Gtk.Button export_button;

        private ComparisonManager comparison_manager;
        private AutocompleteDropdown autocomplete_dropdown;
        private QueryHistory? query_history;
        private ComparisonResult? current_comparison_result;
        private GLib.Settings? settings;
        private Gee.ArrayList<CustomServerItem> custom_servers;
        private ulong progress_handler_id = 0;
        private Cancellable? comparison_cancellable = null;

        // Reusable rows - create once, update content
        private Adw.ActionRow fastest_row;
        private Adw.ActionRow slowest_row;
        private Adw.ActionRow avg_row;
        private Adw.ActionRow discrepancy_row;
        private bool stats_rows_added = false;
        private bool discrepancy_row_added = false;

        public ComparisonDialog () {
            // Get query history from singleton if available
            query_history = null;

            // Create reusable rows once
            fastest_row = new Adw.ActionRow () {
                title = "Fastest Server"
            };
            var fastest_icon = new Gtk.Image.from_icon_name (Config.APP_ID + "-fastest-server-symbolic");
            fastest_row.add_prefix (fastest_icon);

            slowest_row = new Adw.ActionRow () {
                title = "Slowest Server"
            };
            var slowest_icon = new Gtk.Image.from_icon_name (Config.APP_ID + "-slowest-server-symbolic");
            slowest_row.add_prefix (slowest_icon);

            avg_row = new Adw.ActionRow () {
                title = "Average Query Time"
            };
            var avg_icon = new Gtk.Image.from_icon_name (Config.APP_ID + "-average-query-time-symbolic");
            avg_row.add_prefix (avg_icon);

            discrepancy_row = new Adw.ActionRow () {
                title = "Discrepancies Found",
                subtitle = "Different DNS servers returned different results"
            };
            var warning_icon = new Gtk.Image.from_icon_name ("dialog-warning-symbolic");
            warning_icon.add_css_class ("warning");
            discrepancy_row.add_prefix (warning_icon);
        }

        construct {
            comparison_manager = ComparisonManager.get_instance ();
            custom_servers = new Gee.ArrayList<CustomServerItem> ();
            settings = try_get_settings ();

            // Initialize autocomplete dropdown with domain entry
            autocomplete_dropdown = new AutocompleteDropdown (domain_entry);

            setup_ui ();
            load_custom_servers ();
            connect_signals ();
        }

        public void set_query_history (QueryHistory history) {
            query_history = history;
            if (autocomplete_dropdown != null) {
                autocomplete_dropdown.set_query_history (history);
            }
        }

        public void set_initial_domain (string domain) {
            string trimmed = domain.strip ();
            if (trimmed.length > 0) {
                domain_entry.text = trimmed;
                validate_input ();
            }
        }

        private GLib.Settings? try_get_settings () {
            var source = GLib.SettingsSchemaSource.get_default ();
            if (source == null) {
                return null;
            }
            var schema = source.lookup (Config.APP_ID, true);
            if (schema == null || !schema.has_key (CUSTOM_SERVERS_KEY)) {
                return null;
            }
            return new GLib.Settings.full (schema, null, null);
        }

        private void setup_ui () {
            record_type_dropdown.model = UiUtils.create_common_record_type_model ();
            record_type_dropdown.selected = 0;
        }

        private void connect_signals () {
            compare_button.clicked.connect (perform_comparison);
            export_button.clicked.connect (export_results);
            back_button.clicked.connect (go_to_config_page);
            new_comparison_button.clicked.connect (go_to_config_page);

            domain_entry.changed.connect (validate_input);
            domain_entry.activate.connect (() => {
                if (compare_button.sensitive) {
                    perform_comparison ();
                }
            });

            google_switch.notify["active"].connect (validate_input);
            cloudflare_switch.notify["active"].connect (validate_input);
            quad9_switch.notify["active"].connect (validate_input);
            opendns_switch.notify["active"].connect (validate_input);
            system_switch.notify["active"].connect (validate_input);

            add_custom_server_button.clicked.connect (on_add_custom_server);
            custom_server_entry.entry_activated.connect (on_add_custom_server);
            custom_server_entry.changed.connect (() => {
                clear_custom_server_error ();
                add_custom_server_button.sensitive = custom_server_entry.text.strip ().length > 0;
            });

            this.closed.connect (() => {
                if (comparison_cancellable != null) {
                    comparison_cancellable.cancel ();
                    comparison_cancellable = null;
                }
                disconnect_progress_handler ();
            });

            validate_input ();
        }

        private void disconnect_progress_handler () {
            if (progress_handler_id != 0 && comparison_manager != null) {
                SignalHandler.disconnect (comparison_manager, progress_handler_id);
                progress_handler_id = 0;
            }
        }

        private Gee.ArrayList<string> get_preset_servers_list () {
            var list = new Gee.ArrayList<string> ();
            foreach (var preset in PRESET_SERVERS) {
                list.add (preset);
            }
            return list;
        }

        private void load_custom_servers () {
            if (settings == null) {
                return;
            }

            string[] saved = settings.get_strv (CUSTOM_SERVERS_KEY);
            var preset_list = get_preset_servers_list ();
            var loaded = new Gee.ArrayList<string> ();

            foreach (var raw_server in saved) {
                string server = raw_server.strip ();
                if (!ValidationUtils.validate_dns_server (server)) {
                    continue;
                }
                if (ComparisonManager.is_duplicate_server (server, preset_list) ||
                    ComparisonManager.is_duplicate_server (server, loaded)) {
                    continue;
                }
                loaded.add (server);
                add_custom_server_row (server, true, false);
            }
        }

        private void save_custom_servers () {
            if (settings == null) {
                return;
            }

            string[] servers = new string[custom_servers.size];
            for (int i = 0; i < custom_servers.size; i++) {
                servers[i] = custom_servers[i].address;
            }
            settings.set_strv (CUSTOM_SERVERS_KEY, servers);
        }

        private void on_add_custom_server () {
            string candidate = custom_server_entry.text.strip ();
            if (candidate.length == 0) {
                return;
            }

            if (!ValidationUtils.validate_dns_server (candidate)) {
                show_custom_server_error ("Invalid DNS server address. Enter an IPv4 address, IPv6 address, or hostname.");
                return;
            }

            var preset_list = get_preset_servers_list ();
            if (ComparisonManager.is_duplicate_server (candidate, preset_list)) {
                show_custom_server_error ("This server is already in the preset list above.");
                return;
            }

            var existing_custom = new Gee.ArrayList<string> ();
            foreach (var item in custom_servers) {
                existing_custom.add (item.address);
            }
            if (ComparisonManager.is_duplicate_server (candidate, existing_custom)) {
                show_custom_server_error ("This custom DNS server has already been added.");
                return;
            }

            clear_custom_server_error ();
            add_custom_server_row (candidate, true, true);
            custom_server_entry.text = "";
            validate_input ();
        }

        private void add_custom_server_row (string server, bool active, bool persist) {
            var row = new Adw.ActionRow () {
                title = server,
                subtitle = get_custom_server_subtitle (server),
                use_markup = false
            };

            var toggle_switch = new Gtk.Switch () {
                active = active,
                valign = Gtk.Align.CENTER
            };
            toggle_switch.notify["active"].connect (validate_input);

            var remove_button = new Gtk.Button.from_icon_name ("user-trash-symbolic") {
                valign = Gtk.Align.CENTER,
                tooltip_text = "Remove custom server"
            };
            remove_button.add_css_class ("flat");

            var item = new CustomServerItem (server, row, toggle_switch);

            remove_button.clicked.connect (() => {
                remove_custom_server (item);
            });

            row.add_suffix (toggle_switch);
            row.add_suffix (remove_button);

            custom_servers.add (item);
            custom_servers_group.add (row);

            if (persist) {
                save_custom_servers ();
            }
        }

        private void remove_custom_server (CustomServerItem item) {
            custom_servers_group.remove (item.row);
            custom_servers.remove (item);
            save_custom_servers ();
            validate_input ();
        }

        private string get_custom_server_subtitle (string server) {
            string host;
            int port;
            if (ValidationUtils.parse_dns_server_endpoint (server, out host, out port)) {
                string kind;
                if (ValidationUtils.is_valid_ipv4 (host)) {
                    kind = "Custom IPv4 resolver";
                } else if (ValidationUtils.is_valid_ipv6 (host)) {
                    kind = "Custom IPv6 resolver";
                } else {
                    kind = "Custom hostname resolver";
                }
                return port > 0 ? @"$kind (port $port)" : kind;
            }
            return "Custom DNS resolver";
        }

        private void show_custom_server_error (string message) {
            custom_server_error_label.label = message;
            custom_server_error_label.visible = true;
            custom_server_entry.add_css_class ("error");
        }

        private void clear_custom_server_error () {
            custom_server_error_label.visible = false;
            custom_server_entry.remove_css_class ("error");
        }

        private void validate_input () {
            var domain = domain_entry.text.strip ();

            var server_count = 0;
            if (google_switch.active) server_count++;
            if (cloudflare_switch.active) server_count++;
            if (quad9_switch.active) server_count++;
            if (opendns_switch.active) server_count++;
            if (system_switch.active) server_count++;

            foreach (var item in custom_servers) {
                if (item.toggle_switch.active) {
                    server_count++;
                }
            }

            compare_button.sensitive = domain.length > 0 && server_count >= 2;
        }

        private void go_to_config_page () {
            if (comparison_cancellable != null) {
                comparison_cancellable.cancel ();
                comparison_cancellable = null;
            }
            disconnect_progress_handler ();
            view_stack.visible_child_name = "config";
            clear_results_display ();
            results_box.visible = false;
            progress_bar.visible = false;
            validate_input ();
        }

        private void go_to_results_page () {
            view_stack.visible_child_name = "results";
        }

        private void perform_comparison () {
            var domain = domain_entry.text.strip ();
            if (domain.length == 0) return;

            var record_type = get_selected_record_type ();
            var servers = new Gee.ArrayList<string> ();

            if (google_switch.active) servers.add ("8.8.8.8");
            if (cloudflare_switch.active) servers.add ("1.1.1.1");
            if (quad9_switch.active) servers.add ("9.9.9.9");
            if (opendns_switch.active) servers.add ("208.67.222.222");
            if (system_switch.active) servers.add ("");

            foreach (var item in custom_servers) {
                if (item.toggle_switch.active) {
                    servers.add (item.address);
                }
            }

            if (servers.size < 2) return;

            // IMPORTANT: Clear old results BEFORE switching pages!
            clear_results_display ();

            // Switch to results page and show progress
            go_to_results_page ();
            results_box.visible = false;
            progress_bar.visible = true;
            progress_bar.text = @"Comparing $(servers.size) servers…";
            progress_bar.pulse ();
            compare_button.sensitive = false;

            disconnect_progress_handler ();
            progress_handler_id = comparison_manager.comparison_progress.connect ((completed, total) => {
                if (progress_bar.visible && total > 0) {
                    progress_bar.text = @"Queried $completed of $total servers…";
                }
            });

            Timeout.add (100, () => {
                if (progress_bar.visible) {
                    progress_bar.pulse ();
                    return true;
                }
                return false;
            });

            if (comparison_cancellable != null) {
                comparison_cancellable.cancel ();
            }
            comparison_cancellable = new Cancellable ();
            var active_cancellable = comparison_cancellable;

            comparison_manager.set_servers (servers);
            comparison_manager.compare_servers.begin (domain, record_type, false, false, false, active_cancellable, (obj, res) => {
                disconnect_progress_handler ();
                var result = comparison_manager.compare_servers.end (res);
                if (active_cancellable.is_cancelled ()) {
                    return;
                }
                if (result != null) {
                    display_results (result);
                }

                progress_bar.visible = false;
                results_box.visible = true;
                validate_input ();
            });
        }

        private void display_results (ComparisonResult result) {
            debug ("=== DISPLAYING RESULTS for %s (%d servers) ===",
                   result.domain, result.server_results.size);

            // Store result for exporting
            current_comparison_result = result;

            // Update domain label
            var record_type_str = result.record_type.to_string ();
            domain_label.label = @"$(result.domain) ($(record_type_str))";

            results_box.visible = true;

            var fastest = result.get_fastest_result ();
            var slowest = result.get_slowest_result ();
            var avg_time = result.get_average_query_time ();

            // Update fastest row content
            if (fastest != null) {
                var server_name = get_server_display_name (fastest.dns_server);
                fastest_row.subtitle = @"$(server_name) - $((int)fastest.query_time_ms)ms";
            } else {
                fastest_row.subtitle = "N/A";
            }

            // Update slowest row content
            if (slowest != null) {
                var server_name = get_server_display_name (slowest.dns_server);
                slowest_row.subtitle = @"$(server_name) - $((int)slowest.query_time_ms)ms";
            } else {
                slowest_row.subtitle = "N/A";
            }

            // Update average row content
            avg_row.subtitle = fastest != null ? @"$((int)avg_time)ms" : "N/A";

            // Add rows to stats_group only once
            if (!stats_rows_added) {
                stats_group.add (fastest_row);
                stats_group.add (slowest_row);
                stats_group.add (avg_row);
                stats_rows_added = true;
            }

            bool has_discrepancies = result.has_discrepancies ();
            bool has_status_discrepancies = result.has_status_discrepancies ();

            // Show/hide discrepancy row based on results
            if (has_discrepancies) {
                discrepancy_row.subtitle = result.get_discrepancy_summary ();
                if (!discrepancy_row_added) {
                    discrepancy_group.add (discrepancy_row);
                    discrepancy_row_added = true;
                }
                discrepancy_group.visible = true;
                results_group.description = "Differing records and response statuses are highlighted below";
            } else {
                discrepancy_group.visible = false;
                results_group.description = "All compared resolvers returned consistent results";
            }

            var common_keys = result.get_common_record_keys ();

            foreach (var server_result in result.server_results) {
                var server_name = get_server_display_name (server_result.dns_server);
                var server_group = new Adw.PreferencesGroup () {
                    title = server_name,
                    hexpand = true,
                    valign = Gtk.Align.START
                };
                if (server_result.responding_server != null &&
                    server_result.responding_server.length > 0 &&
                    server_name == "System Default") {
                    server_group.description = @"Answered by $(server_result.responding_server)";
                }
                server_group.header_suffix = create_status_badge (server_result.status);

                if (server_result.status == QueryStatus.SUCCESS) {
                    var time_row = new Adw.ActionRow () {
                        title = "Query Time",
                        subtitle = @"$((int)server_result.query_time_ms)ms",
                        use_markup = false
                    };
                    var time_icon = new Gtk.Image.from_icon_name (Config.APP_ID + "-query-time-symbolic");
                    time_row.add_prefix (time_icon);
                    server_group.add (time_row);

                    int answer_count = server_result.answer_section.size;
                    string count_subtitle = answer_count == 0
                        ? "No answers (NODATA)"
                        : @"$(answer_count) $(answer_count == 1 ? "answer" : "answers")";

                    var count_row = new Adw.ActionRow () {
                        title = "Records Found",
                        subtitle = count_subtitle,
                        use_markup = false
                    };
                    var count_icon = new Gtk.Image.from_icon_name ("folder-documents-symbolic");
                    count_row.add_prefix (count_icon);
                    if (answer_count == 0 && has_discrepancies) {
                        count_row.add_css_class ("warning");
                        count_row.add_suffix (create_diff_badge ("No answers returned while other resolvers differed"));
                    }
                    server_group.add (count_row);

                    foreach (var record in server_result.answer_section) {
                        var record_row = new Adw.ActionRow () {
                            title = record.name,
                            subtitle = record.get_display_value (),
                            subtitle_selectable = true,
                            use_markup = false
                        };

                        string icon_name = get_record_type_icon (record.record_type);
                        var type_icon = new Gtk.Image.from_icon_name (icon_name);
                        type_icon.tooltip_text = record.record_type.to_string ();
                        record_row.add_prefix (type_icon);

                        if (has_discrepancies && !common_keys.contains (ComparisonResult.get_record_key (record))) {
                            record_row.add_css_class ("warning");
                            record_row.add_suffix (create_diff_badge ("Not returned by all compared resolvers"));
                        }

                        server_group.add (record_row);
                    }
                } else {
                    var error_row = new Adw.ActionRow () {
                        title = get_short_status_label (server_result.status),
                        subtitle = server_result.status.to_string (),
                        use_markup = false
                    };
                    bool is_timeout = server_result.status == QueryStatus.TIMEOUT;
                    var icon = new Gtk.Image.from_icon_name (is_timeout ? "dialog-warning-symbolic" : "dialog-error-symbolic");
                    icon.add_css_class (is_timeout ? "warning" : "error");
                    error_row.add_prefix (icon);
                    error_row.add_css_class (is_timeout ? "warning" : "error");

                    if (has_status_discrepancies) {
                        error_row.add_suffix (create_diff_badge ("Response status differs from other compared resolvers"));
                    }
                    server_group.add (error_row);

                    if (server_result.query_time_ms > 0) {
                        var time_row = new Adw.ActionRow () {
                            title = "Query Time",
                            subtitle = @"$((int)server_result.query_time_ms)ms",
                            use_markup = false
                        };
                        var time_icon = new Gtk.Image.from_icon_name (Config.APP_ID + "-query-time-symbolic");
                        time_row.add_prefix (time_icon);
                        server_group.add (time_row);
                    }
                }

                var flow_child = new Gtk.FlowBoxChild () {
                    child = server_group,
                    focusable = false,
                    valign = Gtk.Align.START
                };
                results_container.append (flow_child);
            }
        }

        private Gtk.Widget create_status_badge (QueryStatus status) {
            var badge = new Gtk.Label (get_short_status_label (status)) {
                valign = Gtk.Align.CENTER,
                tooltip_text = status.to_string ()
            };
            badge.add_css_class ("caption");
            badge.add_css_class ("heading");

            switch (status) {
                case QueryStatus.SUCCESS:
                    badge.add_css_class ("success");
                    break;
                case QueryStatus.TIMEOUT:
                    badge.add_css_class ("warning");
                    break;
                default:
                    badge.add_css_class ("error");
                    break;
            }

            return badge;
        }

        private Gtk.Widget create_diff_badge (string tooltip) {
            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4) {
                valign = Gtk.Align.CENTER,
                tooltip_text = tooltip
            };

            var icon = new Gtk.Image.from_icon_name ("dialog-warning-symbolic") {
                pixel_size = 14
            };
            icon.add_css_class ("warning");
            box.append (icon);

            var label = new Gtk.Label ("Differs");
            label.add_css_class ("caption");
            label.add_css_class ("heading");
            label.add_css_class ("warning");
            box.append (label);

            return box;
        }

        private string get_short_status_label (QueryStatus status) {
            switch (status) {
                case QueryStatus.SUCCESS: return "SUCCESS";
                case QueryStatus.NXDOMAIN: return "NXDOMAIN";
                case QueryStatus.SERVFAIL: return "SERVFAIL";
                case QueryStatus.REFUSED: return "REFUSED";
                case QueryStatus.TIMEOUT: return "TIMEOUT";
                case QueryStatus.NETWORK_ERROR: return "NETWORK ERROR";
                case QueryStatus.INVALID_DOMAIN: return "INVALID";
                case QueryStatus.NO_DIG_COMMAND: return "NO DIG";
                default: return "ERROR";
            }
        }

        private void clear_results_display () {
            // Stats rows are reusable - no need to remove, just update content
            // Discrepancy row is reusable - just hide the group
            discrepancy_group.visible = false;
            results_group.description = "";

            // Only clear the server results (FlowBoxChildren in results_container)
            UiUtils.clear_children (results_container);
        }

        private string get_server_display_name (string dns_server) {
            if (dns_server == null || dns_server.strip () == "" || dns_server.strip ().down () == "system default") {
                return "System Default";
            }
            string trimmed = dns_server.strip ();
            switch (trimmed) {
                case "8.8.8.8": return "Google DNS (8.8.8.8)";
                case "1.1.1.1": return "Cloudflare DNS (1.1.1.1)";
                case "9.9.9.9": return "Quad9 DNS (9.9.9.9)";
                case "208.67.222.222": return "OpenDNS (208.67.222.222)";
                default: return trimmed;
            }
        }

        private string get_record_type_icon (RecordType record_type) {
            switch (record_type) {
                case RecordType.A:
                    return "network-wired-symbolic";  // IPv4
                case RecordType.AAAA:
                    return "network-wireless-symbolic";  // IPv6
                case RecordType.CNAME:
                    return "go-jump-symbolic";  // Alias/redirect
                case RecordType.MX:
                    return "mail-send-symbolic";  // Mail server
                case RecordType.NS:
                    return "network-server-symbolic";  // Name server
                case RecordType.TXT:
                    return "text-x-generic-symbolic";  // Text record
                case RecordType.SOA:
                    return "emblem-system-symbolic";  // Authority
                case RecordType.PTR:
                    return "go-previous-symbolic";  // Reverse lookup
                case RecordType.SRV:
                    return "preferences-system-symbolic";  // Service
                default:
                    return "text-x-generic-symbolic";  // Generic fallback
            }
        }

        private RecordType get_selected_record_type () {
            return UiUtils.get_selected_record_type (record_type_dropdown);
        }

        private void export_results () {
            if (current_comparison_result == null) {
                return;
            }

            // Default filename: comparison.{domain}.{date}.json
            var domain = current_comparison_result.domain;
            var date = current_comparison_result.timestamp.format ("%Y-%m-%d");

            var file_dialog = UiUtils.create_file_dialog (
                "Export Comparison Results",
                @"comparison.$(domain).$(date).json",
                { "JSON (*.json)", "CSV (*.csv)", "Plain Text (*.txt)", "All Files" },
                { "*.json", "*.csv", "*.txt", "*" }
            );

            // Show save dialog
            file_dialog.save.begin (this.get_root () as Gtk.Window, null, (obj, res) => {
                try {
                    var file = file_dialog.save.end (res);
                    if (file != null) {
                        // Determine format based on file extension
                        var filename = file.get_basename ();
                        ExportFormat format = ExportFormat.JSON;

                        if (filename.has_suffix (".csv")) {
                            format = ExportFormat.CSV;
                        } else if (filename.has_suffix (".txt")) {
                            format = ExportFormat.TEXT;
                        }

                        // Export the results
                        var export_manager = ExportManager.get_instance ();
                        export_manager.export_multiple_results.begin (
                            current_comparison_result.server_results,
                            file,
                            format,
                            (obj2, res2) => {
                                bool success = export_manager.export_multiple_results.end (res2);
                                if (success) {
                                    // Show success message
                                    var success_dialog = new Adw.AlertDialog (
                                        "Export Successful",
                                        @"Comparison results have been exported to:\n$(file.get_path ())"
                                    );
                                    success_dialog.add_response ("ok", "OK");
                                    success_dialog.set_response_appearance ("ok", Adw.ResponseAppearance.SUGGESTED);
                                    success_dialog.present (this.get_root () as Gtk.Window);
                                } else {
                                    // Show error dialog
                                    var error_dialog = new Adw.AlertDialog (
                                        "Export Failed",
                                        "Could not export comparison results. Please check the file path and permissions."
                                    );
                                    error_dialog.add_response ("ok", "OK");
                                    error_dialog.set_response_appearance ("ok", Adw.ResponseAppearance.DESTRUCTIVE);
                                    error_dialog.present (this.get_root () as Gtk.Window);
                                }
                            }
                        );
                    }
                } catch (Error e) {
                    warning ("File dialog error: %s", e.message);
                }
            });
        }
    }
}
