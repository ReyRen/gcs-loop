![Image](https://p9-arcosite.byteimg.com/tos-cn-i-goo7wpa0wc/11faa43b83754c089d2ec953306d3e63~tplv-goo7wpa0wc-image.image)

<div align="center">
<a href="#what-can-coze-loop-do">Coze Loop</a> •
<a href="#feature-list">Feature list</a> •
<a href="#quick-start">Quick start</a> •
<a href="#developer-guide">Developer guide</a>
</p>
<p>
  <img alt="License" src="https://img.shields.io/badge/license-apache2.0-blue.svg">
  <img alt="Go Version" src="https://img.shields.io/badge/go-%3E%3D%201.24.0-blue">
  <a href="https://deepwiki.com/coze-dev/coze-loop"><img src="https://deepwiki.com/badge.svg" alt="Ask DeepWiki"></a>
</p>

English | [中文](README.cn.md)

</div>

## What is Coze Loop

[Coze Loop](https://www.coze.cn/loop) is a developer-oriented, platform-level solution focused on the development and operation of AI agents. It addresses various challenges faced during the AI agent development process, providing full lifecycle management capabilities from development, debugging, evaluation, to monitoring.

Based on the commercial version, Coze Loop introduces an open-source edition that offers developers free access to core foundational feature modules. By sharing its core technology framework in an open-source model, developers can customize and extend according to business needs, facilitating community co-construction, sharing, and exchange, helping developers participate in AI agent exploration and practice with zero barriers.

## What can Coze Loop do?

Coze Loop helps developers develop and operate AI Agent more efficiently by providing full lifecycle management capabilities. Whether it is prompt engineering, AI Agent evaluation, or monitoring and optimization after deployment, Coze Loop provides powerful tools and intelligent support, greatly simplifying the development process of AI Agents and enhancing their operational performance and stability.

* **Prompt development**: The Prompt development module of Coze Loop provides developers with end-to-end support for writing, debugging, optimizing, and version management. Through a visual Playground, it enables real-time interactive testing of prompts, allowing developers to intuitively compare the output of different LLMs.
* **Evaluation**: The Coze Loop evaluation module provides developers with systematic evaluation capabilities, enabling automated multi-dimensional testing of prompts and Coze agents' output, such as accuracy, conciseness, compliance, and more.
* **Observability**: Coze Loop provides developers with observability for the entire execution process, fully recording every stage from user input to AI output, including key stages such as prompt parsing, model invocation, and tool execution, and automatically capturing intermediate results and exceptions.

## Feature list

| **Feature** | **Functional points** |
| --- | --- |
| Prompt debugging | *Playground debugging and comparison <br>* Prompt version management |
| Evaluation | *Manage evaluation sets <br> Management evaluator <br>* Manage experiments |
| Observation | SDK trace reporting <br> * Trace data observation |
| Model | Support integration with OpenAI, Volcengine Ark, and other models |

## Quick Start
>
> Refer to [Quick Start](https://github.com/coze-dev/coze-loop/wiki/2.-Quickstart) to learn in detail how to install and deploy the latest version of Coze Loop.

### Docker deployment (Docker Compose)
>
> Please install and start Docker Engine before you start.

Procedure:

1. Clone the source code.
   Run the following command to obtain the latest version of the Coze Loop source code.

   ```Bash
   # Clone the code
   git clone https://github.com/coze-dev/coze-loop.git

   # Enter the coze-loop directory
   cd coze-loop
   ```

2. Configure a model.
   1. Enter the `coze-loop` directory.
   2. Edit the file `release/deployment/docker-compose/conf/model_config.yaml`.
   3. Modify the api_key and model fields. Take Volcengine Ark as an example:
      * api_key: Volcengine Ark API Key. Users in China can refer to the [Volcengine Ark documentation](https://www.volcengine.com/docs/82379/1541594), while users outside China can refer to the [BytePlus ModelArk documentation](https://docs.byteplus.com/en/docs/ModelArk/1361424?utm_source=github&utm_medium=readme&utm_campaign=coze_open_source).
      * model: The Endpoint ID of the Volcengine Ark model access point. Users within China can refer to [the Volcengine Ark documentation](https://www.volcengine.com/docs/82379/1099522); users outside China can refer to [the BytePlus ModelArk documentation](https://docs.byteplus.com/en/docs/ModelArk/1099522?utm_source=github&utm_medium=readme&utm_campaign=coze_open_source).
3. Configure the current host.

   ```Bash
   cp release/deployment/docker-compose/.env.local.example \
      release/deployment/docker-compose/.env.local
   ```

   Set `COZE_LOOP_PUBLIC_BASE_URL` in `.env.local`. This file contains only host-specific URL, port, or credential overrides and is not committed to Git.

4. Start the service.
   Run the following commands to quickly deploy the open-source version of Coze Loop using Docker Compose.

   ```Bash
   # Build and start the services in the background
   # Run in the coze-loop/ directory
   make start
   ```

5. Access the Coze Loop open-source version through your browser `http://localhost:8082`.

### Service operations

For an AMD64 or ARM64 air-gapped site, use [`gcs-loop-offline/README.md`](gcs-loop-offline/README.md) to build and install a complete bundle for that architecture (supporting fresh install, incremental upgrade, and `systemd` service management). Offline startup loads only the packaged images, performs no build or online pull, and can optionally restore a source-server data snapshot.

Run these commands from the repository root. They are the supported operator-facing entry points, so you do not need to remember the underlying Docker Compose file combinations.

| Operation | Command | Description |
| --- | --- | --- |
| Start in the background | `make start` | Generate the OpenAPI document, build the images, and start the services in the background |
| Stop | `make stop` | Stop the services while preserving MySQL, Redis, ClickHouse, and MinIO data |
| Apply configuration and restart | `make restart` | Reconcile long-running containers without a build, then restart the backend |
| Follow logs | `make logs` | Show the latest 200 log lines and continue following them; `Ctrl+C` exits log viewing without stopping services |
| Show status | `make status` | Show the current state of all service containers |
| Validate configuration | `make config` | Show the detected architecture and validate the final Compose configuration |

> Run `make start` after backend code or dependency changes. When only Docker configuration or environment files change, run `make restart`; it applies the configuration without rerunning one-shot initialization containers.

#### Backend-only deployment

For a host that only provides backend services, add the following settings to `release/deployment/docker-compose/.env.local`:

```env
GCS_LOOP_APP_BUILD_TARGET=backend-runtime
GCS_LOOP_BACKEND_ONLY=true
```

Continue to use `make start`. This mode skips all Node/Rush frontend build stages and serves no UI. Nginx remains only as the `/api`, `/v1`, API documentation, and MinIO file gateway, so the existing service port and image URLs remain unchanged.

#### AMD64 and ARM64

The repository keeps one copy of the business code, Compose service definitions, and build flow. `make start` uses `uname -m` to select the appropriate configuration automatically:

- `release/deployment/docker-compose/env/amd64.env` for `x86_64/amd64` images.
- `release/deployment/docker-compose/env/arm64.env` for `aarch64/arm64` images.
- `release/deployment/docker-compose/env/common.env` for settings shared by both architectures.
- `release/deployment/docker-compose/.env.local` for host-specific settings, loaded last as an override.

AMD64 and ARM64 both use `make start` directly, with identical build, deployment, status, and log commands. `make stop` preserves the MySQL, Redis, ClickHouse, and MinIO volumes.

> [!WARNING]
> If you want to deploy Coze Loop in a public network environment, it is recommended to assess security risks before you begin, and take corresponding protection measures. Possible security risks include account registration functions, Coze Server listening address configurations, SSRF (Server - Side Request Forgery), and some horizontal privilege escalations in APIs.  For more details, refer to [Quickstart](https://github.com/coze-dev/coze-loop/wiki/2.-Quickstart#security-risks-in-public-networks).

## Use the Coze Loop open source version

* [Prompt development and debugging](https://loop.coze.cn/open/docs/cozeloop/create-prompt): Coze Loop provides a complete prompt development workflow.
* [Evaluation](https://loop.coze.cn/open/docs/cozeloop/evaluation-quick-start): The evaluation functionality of Coze Loop provides standard evaluation data management, an automated evaluation engine, and comprehensive statistics on experimental results.
* [Trace reporting and query](https://loop.coze.cn/open/docs/cozeloop/trace_integrate): Coze Loop supports automatic reporting of traces from prompt debugging sessions created on the platform, enabling real-time tracking of each trace.
* [Open-source Edition usage of the Coze Loop SDK](https://github.com/coze-dev/coze-loop/wiki/8.-Open-source-edition-uses-CozeLoop-SDK): The Coze Loop SDK in three languages is suitable for both commercial and open-source editions. For the Open-source Edition, developers only need to modify some parameter configurations during initialization.

## Developer guide

* [System architecture](https://github.com/coze-dev/coze-loop/wiki/3.-Architecture): Learn about the technical architecture and core components of Coze Loop Open-source Edition.
* [Startup mode](https://github.com/coze-dev/coze-loop/wiki/4.-Service-startup-modes): When installing and deploying Coze Loop Open-source Edition, the default development mode allows backend file modifications without requiring service redeployment.
* [Model configuration](https://github.com/coze-dev/coze-loop/wiki/5.-Model-configuration): Coze Loop Open-source Edition supports various LLM models through the Eino framework. Refer to this document to view the supported model list and learn how to configure models.
* [Code development and testing](https://github.com/coze-dev/coze-loop/wiki/6.-Code-development-and-testing): Learn how to perform secondary development and testing based on Coze Loop Open-source Edition.
* [Fault troubleshooting](https://github.com/coze-dev/coze-loop/wiki/7.-Troubleshooting): Learn how to check container status and system logs.

## License

This project uses the Apache 2.0 license. For more details, please refer to the [LICENSE](LICENSE) file.

## Community Contributions

We welcome community contributions. For contribution guidelines, please refer to [CONTRIBUTING](CONTRIBUTING.md) and [Code of conduct](CODE_OF_CONDUCT.md). We look forward to your contributions!

## Security and Privacy

If you identify potential security issues in this project or believe you may have found one, please notify Bytedance's security team via our [Security Center](https://security.bytedance.com/src) or [Vulnerability Report Email](sec@bytedance.com).

Please **do not** create public GitHub Issues.

## Join the Community

We are committed to building an open and friendly developer community. All developers interested in AI Agent development are welcome to join us!

### Issue Reports & Feature Requests

To efficiently track and resolve issues while ensuring transparency and collaboration, we recommend participating through:

* **GitHub Issues**: [Submit bug reports or feature requests](https://github.com/coze-dev/coze-loop/issues)
* **Pull Requests**: [Contribute code or documentation improvements](https://github.com/coze-dev/coze-loop/pulls)

### Technical Discussion & Communication

Join our technical discussion groups to share experiences with other developers and stay updated with the latest project developments:

* Lark Group Chat: Scan the QR code below on the Lark mobile app to join the Coze Loop technical discussion group.

![Image](https://p9-arcosite.byteimg.com/tos-cn-i-goo7wpa0wc/818dd6ec45d24041873ca101681186c1~tplv-goo7wpa0wc-image.image)

* Discord Server: [Coze Community](https://discord.com/invite/sTVN9EVS4B)

* Telegram Group: [Coze](https://t.me/+pP9CkPnomDA0Mjgx)

## Acknowledgments

Thanks to all developers and community members who contributed to the Coze Loop project Special thanks:

* LLM integration support provided by the [Eino](https://github.com/cloudwego/eino) framework team
* High-performance frameworks developed by the [CloudWeGo](https://www.cloudwego.io) team
* All users who participated in testing and feedback
