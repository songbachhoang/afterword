-- Build settings. DROPBOX_APP_KEY is the public key of Carta's own Dropbox app (PKCE apps
-- have no secret). Leave it nil to have Carta ask for a key when linking Dropbox.
return {
    DROPBOX_APP_KEY = nil,
}
