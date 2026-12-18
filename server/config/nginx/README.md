## Usage with nginx (1.6.x on Ubuntu 14.04)
On Ubuntu systems, do the following:

 1. copy the files from `config/external/nginx/etc/nginx/sites-available` into your `/etc/nginx/sites-available/` directory.
 2. Copy the files from `config/external/nginx/etc/nginx/conf.d` to your `/etc/nginx/conf.d` directory.
 3. Create an `/etc/nginx/sites-enabled` directory on your box if you do not have one.
 4. Create a symlink for the DSP: `$ sudo ln -s /etc/nginx/sites-available/dsp.single.local /etc/nginx/sites-enabled/dsp.local`

Edit the newly files accordingly to match your system configuration (i.e. log location, server name, etc.).

## Sign-in request limits
`conf.d/dreamfactory.http.conf` and `df-locations.conf` limit the sign-in and password requests each client address can send (`POST` to `user/session` and `system/admin/session`, `POST`, `PUT` and `PATCH` to `user/password`, `system/admin/password`, `user/profile`, `system/admin/profile` and `user/register` under `/api/` or another one-segment `DF_API_ROUTE_PREFIX`, and `POST` to `/mcp/<service>/login`, `/aauth/interact` and `/aauth/grants`): 10 per second with bursts of 20 more, and 10 at the same time. Requests with HTTP Basic credentials, which DreamFactory checks like a sign-in on any API path, count toward the limit of 10 at the same time as well. Requests over a limit get HTTP `429` with a JSON error body from nginx. Behind a reverse proxy or load balancer, add a `set_real_ip_from` line for each proxy address in `conf.d/dreamfactory.http.conf` and list the same entries in `DF_LOGIN_TRUSTED_PROXIES` in DreamFactory's `.env`.

## Other OSes
CentOS and Redhat have similar virtual-host setups and you should be able to adapt the included files easily.

### Windows
You're on your own bud.
