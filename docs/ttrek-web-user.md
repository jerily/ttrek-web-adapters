# accounts

## accounts google_login return_to

With `ttrek-web-user` mounted, any generated handler can use this command, including a signed-out GET. Supply a local destination such as `/trips` or `/trips?tab=upcoming`. An invalid destination produces HTTP 422.

The result is a dictionary. `enabled` is a boolean. When enabled, `login_url` points to the mounted account login page with an encoded return destination. Otherwise the URL is empty. The account page presents the Google button and handles the session, CSRF-protected POST and OAuth callback. The project owner connects Google sign-in for an HTTPS preview in App settings.

```tcl
proc ::app::welcome {request params user} {
    set login [accounts google_login /trips]
    render welcome.jinja [dict create google_enabled [list BOOL [dict get $login enabled]] \
        login_url [list S [dict get $login login_url]]]
}
```

```jinja
{% if google_enabled %}<a href="{{ login_url }}">Sign in to view your trips</a>{% endif %}
```

Smoke validation exercises the enabled form with the draft mount prefix. Use `preview_capabilities` for the project's actual connection status.
