mock_provider "cloudflare" {}

variables {
  account_id = "0123456789abcdef0123456789abcdef"
  domain     = "example.com"
  proton = {
    verification = "verification-value"
    dkim_target  = "dkim-target"
    dmarc        = "v=DMARC1; p=quarantine"
  }
}

run "the_mail_records_keep_their_keys_names_and_types" {
  command = plan

  assert {
    condition = { for key, record in cloudflare_dns_record.mail : key => "${record.type} ${record.name}" } == {
      verification = "TXT example.com"
      spf          = "TXT example.com"
      mx_default   = "MX example.com"
      mx_sec       = "MX example.com"
      dmarc        = "TXT _dmarc.example.com"
      dkim_1       = "CNAME protonmail._domainkey.example.com"
      dkim_2       = "CNAME protonmail2._domainkey.example.com"
      dkim_3       = "CNAME protonmail3._domainkey.example.com"
    }
    error_message = "A renamed key destroys and recreates its MX, SPF, DKIM, DMARC or verification record."
  }
}

run "only_the_txt_contents_are_wrapped_in_double_quotes" {
  command = plan

  assert {
    condition = { for key, record in cloudflare_dns_record.mail : key => record.content } == {
      verification = "\"protonmail-verification=verification-value\""
      spf          = "\"v=spf1 include:_spf.protonmail.ch ~all\""
      mx_default   = "mail.protonmail.ch"
      mx_sec       = "mailsec.protonmail.ch"
      dmarc        = "\"v=DMARC1; p=quarantine\""
      dkim_1       = "protonmail.domainkey.dkim-target.domains.proton.ch"
      dkim_2       = "protonmail2.domainkey.dkim-target.domains.proton.ch"
      dkim_3       = "protonmail3.domainkey.dkim-target.domains.proton.ch"
    }
    error_message = "The API stores TXT contents in double quotes and the other contents without."
  }
}

run "only_the_mx_records_have_a_priority" {
  command = plan

  assert {
    condition = { for key, record in cloudflare_dns_record.mail : key => record.priority if record.priority != null } == {
      mx_default = 10
      mx_sec     = 20
    }
    error_message = "mail.protonmail.ch must come before mailsec.protonmail.ch, and no other record has a priority."
  }
}

run "no_proton_settings_give_no_mail_record" {
  command = plan

  variables {
    proton = null
  }

  assert {
    condition     = length(cloudflare_dns_record.mail) == 0
    error_message = "A domain without Proton Mail must have no mail record."
  }
}

run "lets_encrypt_is_the_only_issuer_by_default" {
  command = plan

  assert {
    condition = { for key, record in cloudflare_dns_record.caa : key => "${record.data.flags} ${record.data.tag} ${record.data.value}" } == {
      "issue_letsencrypt.org"     = "0 issue letsencrypt.org"
      "issuewild_letsencrypt.org" = "0 issuewild letsencrypt.org"
    }
    error_message = "The default issuer must have one issue and one issuewild record."
  }
}

run "each_caa_issuer_has_an_issue_and_an_issuewild_record" {
  command = plan

  variables {
    caa_issuers = ["letsencrypt.org", "pki.goog"]
  }

  assert {
    condition = { for key, record in cloudflare_dns_record.caa : key => "${record.type} ${record.name} ${record.data.tag} ${record.data.value}" } == {
      "issue_letsencrypt.org"     = "CAA example.com issue letsencrypt.org"
      "issuewild_letsencrypt.org" = "CAA example.com issuewild letsencrypt.org"
      "issue_pki.goog"            = "CAA example.com issue pki.goog"
      "issuewild_pki.goog"        = "CAA example.com issuewild pki.goog"
    }
    error_message = "Each issuer must have one issue and one issuewild record on the apex."
  }
}

run "no_caa_issuer_gives_no_caa_record" {
  command = plan

  variables {
    caa_issuers = []
  }

  assert {
    condition     = length(cloudflare_dns_record.caa) == 0
    error_message = "An empty list of issuers must disable the CAA records."
  }
}

run "the_baseline_settings_apply_by_default" {
  command = plan

  assert {
    condition = { for key, setting in cloudflare_zone_setting.this : key => setting.value } == {
      ssl                      = "strict"
      always_use_https         = "on"
      min_tls_version          = "1.2"
      tls_1_3                  = "on"
      automatic_https_rewrites = "on"
    }
    error_message = "A zone without overrides must have the baseline settings."
  }
}

run "zone_settings_override_the_baseline_per_key" {
  command = plan

  variables {
    zone_settings = {
      ssl    = "full"
      brotli = "on"
    }
  }

  assert {
    condition = { for key, setting in cloudflare_zone_setting.this : key => setting.value } == {
      ssl                      = "full"
      always_use_https         = "on"
      min_tls_version          = "1.2"
      tls_1_3                  = "on"
      automatic_https_rewrites = "on"
      brotli                   = "on"
    }
    error_message = "An override must replace or add its own key and leave the rest of the baseline."
  }
}
