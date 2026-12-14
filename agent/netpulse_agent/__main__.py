"""CLI: netpulse-agent --config config.yaml [--once]"""

import argparse
import asyncio
import json
import logging
from pathlib import Path

import httpx

from .config import load_config, load_token
from .runner import USER_AGENT, collect_once, run_forever


def main() -> None:
    parser = argparse.ArgumentParser(prog="netpulse-agent")
    parser.add_argument("--config", type=Path, default=Path("config.yaml"))
    parser.add_argument(
        "--once",
        action="store_true",
        help="Collect once and print the payload as JSON, without sending it.",
    )
    parser.add_argument("--log-level", default="INFO")
    args = parser.parse_args()

    logging.basicConfig(
        level=args.log_level.upper(),
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )
    cfg = load_config(args.config)

    if args.once:

        async def once() -> dict:
            async with httpx.AsyncClient(headers={"User-Agent": USER_AGENT}) as client:
                return await collect_once(cfg, client)

        print(json.dumps(asyncio.run(once()), indent=2))
        return

    token = load_token()
    try:
        asyncio.run(run_forever(cfg, token))
    except KeyboardInterrupt:
        logging.getLogger("netpulse.agent").info("stopped")


if __name__ == "__main__":
    main()
