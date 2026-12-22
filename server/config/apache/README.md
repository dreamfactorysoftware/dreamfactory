## Usage with Apache
On Ubuntu systems, copy the files from `config/external/apache/etc/apache2/sites-available` into your `/etc/apache2/sites-available/` directory.

Once there you can enable them and enable as follows:

### Enable
The sites carry the rewrite rules of `public/.htaccess` (`AllowOverride None`), so `mod_rewrite` must be enabled:
```
$ sudo a2enmod rewrite
$ sudo a2ensite dsp.local ssl-dsp.local && sudo service apache2 restart
```

### Disable
```
$ sudo a2dissite dsp.local ssl-dsp.local && sudo service apache2 restart
```

## Sign-in request limits
DreamFactory limits failed sign-ins itself (`DF_LOGIN_MAX_ATTEMPTS`, `DF_LOGIN_MAX_ATTEMPTS_PER_IP`, `DF_LOGIN_DECAY_SECONDS` and, behind a proxy, `DF_LOGIN_TRUSTED_PROXIES` in `.env`). These sites add no request limits of their own. To limit sign-in and password requests per client address in Apache as well (the nginx configurations limit `POST` requests to `/api/v2/user/session` and `/api/v2/system/admin/session`, and `POST`, `PUT` and `PATCH` requests to `/api/v2/user/password`, `/api/v2/system/admin/password`, `/api/v2/user/profile`, `/api/v2/system/admin/profile` and `/api/v2/user/register`, and requests with HTTP Basic credentials to 10 at the same time per client address), use a module such as mod_qos (`QS_LocRequestLimitMatch`, `QS_SrvMaxConnPerIP`) or mod_evasive, or put a proxy that limits requests in front of Apache.

## Other OSes
CentOS and Redhat have similar virtual-host setups and you should be able to adapt the included files easily.

### Windows
You're on your own bud.
