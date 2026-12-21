
# HOST KINDLING

## TODO

- [ ] Use `make` and run tasks concurrently (go?)
- [ ] Use a daemon to notify of drift or auto-reconcile
- [ ] See initialiaztion

## INITIALIZATION

1. Initialize:

- [ ] **Replace with `make kindle`**

```bash
curl -fsSL https://raw.githubusercontent.com/axjab/etc/server/kindle.sh | bash
```

~Future version~:
```bash
	curl -fsSL https://hosts.alj.cx/kindle.sh | bash
```

**Instead**: from hosts-of-embers: make kindle, install, dry-run 

2. If step 1 worked: `git clone github:axjab/etc` (embed in kindle.sh?)
3. Run `hostcfg` (sets up symlinks). Replace with `embers` command eventually.

## EVENTS

2026 OCTOBER 13

Hosts of embers project is born, designed to take over host provisioning and orchestration
instead of weak Hostfile solution.

2026 AUGUST 11

Named it the 'Hostfile'.

**2026 JULY 31** 

INVENTED A NEW DSL FOR CONFIGURATION INSPIRED BY THE DOCKERFILE. IT SHALL BE THE SOURCE OF TRUTH FOR
THE HOST'S ENVIRONEMENT CONFIGURATION.
