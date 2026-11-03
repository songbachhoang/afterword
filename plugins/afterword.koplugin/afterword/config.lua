-- Build settings. DROPBOX_APP_KEY is the public key of Afterword's own Dropbox app (PKCE apps
-- have no secret). Leave it nil to have Afterword ask for a key when linking Dropbox.
return {
    DROPBOX_APP_KEY = nil,
}
