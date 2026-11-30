/*
 * digger-vala - DNS lookup tool with GTK interface
 * Copyright (C) 2024-2026 Thiago Fernandes
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */

using Gtk;
using Adw;
using Gee;

namespace Digger {
#if DEVELOPMENT
    [GtkTemplate (ui = "/io/github/tobagin/digger/Devel/dnsbl-dialog.ui")]
#else
    [GtkTemplate (ui = "/io/github/tobagin/digger/dnsbl-dialog.ui")]
#endif
    public class DnsblDialog : Adw.Dialog {
        [GtkChild]
        private unowned Adw.EntryRow input_entry;
        
        [GtkChild]
        private unowned Gtk.Box results_box;
        
        [GtkChild]
        private unowned Gtk.Label status_label;
        
        [GtkChild]
        private unowned Gtk.Spinner spinner;

        private DnsblService dnsbl_service;
        
        public DnsblDialog (Gtk.Widget? parent) {
            dnsbl_service = new DnsblService ();
        }

        public void set_initial_target (string target) {
            string trimmed = target.strip ();
            if (trimmed.length > 0) {
                input_entry.text = trimmed;
            }
        }

        [GtkCallback]
        private void on_check_clicked () {
            string input = input_entry.text.strip ();
            if (input.length == 0) return;
            perform_check.begin (input);
        }

        private async void perform_check (string input) {
            spinner.visible = true;
            spinner.start ();
            status_label.visible = true;
            status_label.remove_css_class ("error");
            status_label.label = ValidationUtils.is_valid_ipv4 (input)
                ? "Checking blacklists..."
                : @"Resolving $(input)...";
            input_entry.sensitive = false;
            
            // Clear previous results
            UiUtils.clear_children (results_box);

            string? resolve_error = null;
            string? resolved_ip = yield dnsbl_service.resolve_target_ipv4 (input, out resolve_error);
            if (resolved_ip == null) {
                spinner.stop ();
                spinner.visible = false;
                status_label.add_css_class ("error");
                status_label.label = resolve_error ?? "Invalid IPv4 address or domain.";
                input_entry.sensitive = true;
                return;
            }

            status_label.label = (resolved_ip != input)
                ? @"Checking blacklists for $(resolved_ip) (resolved from $(input))..."
                : @"Checking blacklists for $(resolved_ip)...";

            // Start check
            var results = yield dnsbl_service.check_ip (resolved_ip);

            int listed_count = 0;
            // Populate results
            foreach (var result in results) {
                if (result.status == DnsblStatus.LISTED) {
                    listed_count++;
                }
                var row = create_result_row (result);
                results_box.append (row);
            }

            spinner.stop ();
            spinner.visible = false;
            if (results.size == 0) {
                status_label.add_css_class ("error");
                status_label.label = "No blacklist checks could be completed.";
            } else {
                string target_desc = (resolved_ip != input) ? @"$(input) → $(resolved_ip)" : resolved_ip;
                status_label.label = listed_count == 0
                    ? @"$(target_desc): Clean across $(results.size) blacklists."
                    : @"$(target_desc): Listed on $(listed_count) of $(results.size) blacklists.";
            }
            input_entry.sensitive = true;
        }

        private Adw.ActionRow create_result_row (DnsblResult result) {
            var row = new Adw.ActionRow ();
            row.title = result.provider_name;
            row.subtitle = result.provider;

            string icon_name;
            string status_text;
            string style_class;

            switch (result.status) {
                case DnsblStatus.CLEAN:
                    icon_name = "security-high-symbolic";
                    status_text = "Clean";
                    style_class = "success";
                    break;
                case DnsblStatus.LISTED:
                    icon_name = "dialog-warning-symbolic";
                    status_text = "Listed" + (result.return_code != null ? @" ($(result.return_code))" : "");
                    style_class = "error";
                    break;
                case DnsblStatus.ERROR:
                    icon_name = "dialog-error-symbolic";
                    status_text = "Error";
                    style_class = "error";
                    break;
                default:
                    icon_name = "process-working-symbolic";
                    status_text = "Unknown";
                    style_class = "dim-label";
                    break;
            }

            var icon = new Gtk.Image.from_icon_name (icon_name);
            icon.add_css_class (style_class);
            
            var label = new Gtk.Label (status_text);
            label.add_css_class (style_class);
            label.valign = Gtk.Align.CENTER;

            row.add_suffix (label);
            row.add_prefix (icon);

            return row;
        }
    }
}
