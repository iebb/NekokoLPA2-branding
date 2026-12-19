# Update-service deployment

Implementation and local tests: [public update service](../NekokoLPA2/services/update-service/README.md).

This directory retains the existing Wrangler deployment configuration and package lock. Its entry point imports the public source. Run `git submodule update --init` before bundling or deploying. Deployment is still an explicit operation from this private repository; moving the source does not deploy it or alter D1 data.
