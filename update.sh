#!/usr/bin/env bash

# A pipeline fails when curl fails, not only when its last command does.
set -o pipefail

cd config || exit 1

apex_files=(
	configuration.yaml
	topology.json
	genesis/byron/genesis.json
	genesis/shelley/genesis.json
	genesis/shelley/genesis.alonzo.json
	genesis/shelley/genesis.conway.json
)

# The Apex Fusion sources deliberately track each upstream repository's main
# branch. This script exists to pull the current configuration, so do not pin
# the URLs to commits or tags; review the resulting diff before committing it.
for network in prime-testnet prime-mainnet vector-testnet vector-mainnet; do
	case "$network" in
		prime-testnet) source=prime-docker/main/testnet/node-10.1.4 ;;
		prime-mainnet) source=prime-mainnet-docker/main/mainnet/node-10.1.4 ;;
		vector-testnet) source=vector-docker/main/public-testnet/node-10.4.1 ;;
		vector-mainnet) source=vector-mainnet-docker/main/mainnet/node-10.5.3 ;;
	esac
	baseurl="https://raw.githubusercontent.com/Apex-Fusion/$source/config/node"
	stage=$(mktemp -d ".${network}.update.XXXXXX") || exit 1
	trap 'rm -rf -- "$stage"' EXIT
	for filename in "${apex_files[@]}"; do
		mkdir -p "$stage/$(dirname "$filename")" || exit 1
		curl --fail --silent --show-error --location \
			"$baseurl/$filename" --output "$stage/$filename" || exit 1
		test -s "$stage/$filename" || exit 1
	done
	for filename in "${apex_files[@]}"; do
		mkdir -p "$network/$(dirname "$filename")" || exit 1
		mv -- "$stage/$filename" "$network/$filename" || exit 1
	done
	rm -rf -- "$stage"
	trap - EXIT
done

for network in preview preprod mainnet; do
	mkdir -p $network
	cd $network && \
		for filename in checkpoints.json config{,-bp}.json guardrails-script.plutus peer-snapshot.json topology{,-{genesis-mode,non-bootstrap-peers}}.json {byron,shelley,alonzo,conway,dijkstra}-genesis.json tracer-config.json; do
			# The preview guardrails script is taken from mainnet below.
			if [[ $network == preview && $filename == guardrails-script.plutus ]]; then
				continue
			fi
			curl -sL "https://book.play.dev.cardano.org/environments/$network/$filename" | sed \
				-e 's/127.0.0.1/0.0.0.0/' > "$filename" || exit 1
			test -s "$filename" || rm -f "$filename"
		done
		grep "404.*Not Found" -- ./*.json ./*.plutus 2>/dev/null | cut -d: -f1 | sort -u | xargs rm -f
	cd ..
done

# Mainnet and preprod take the node 12 configuration (envelope Version 5,
# minimum node version 12.0.0, with a Dijkstra genesis) from the pre-release
# environments, which publish the files shipped in the cardano-node 12.0.1
# image. The standard environments still publish the older Version 2 envelope.
for network in mainnet preprod; do
	for filename in config.json dijkstra-genesis.json; do
		curl --fail --silent --show-error --location \
			"https://book.play.dev.cardano.org/environments-pre/$network/$filename" \
			| sed -e 's/127\.0\.0\.1/0.0.0.0/g' > "$network/$filename.tmp" || exit 1
		test -s "$network/$filename.tmp" || exit 1
		mv -- "$network/$filename.tmp" "$network/$filename" || exit 1
	done
done

# The preview Conway genesis names the same constitution script as mainnet, but
# the preview environment serves a different script. Take the mainnet one.
curl --fail --silent --show-error --location \
	"https://book.play.dev.cardano.org/environments/mainnet/guardrails-script.plutus" \
	--output preview/guardrails-script.plutus.tmp || exit 1
grep -q '"cborHex"' preview/guardrails-script.plutus.tmp || exit 1
mv -- preview/guardrails-script.plutus.tmp preview/guardrails-script.plutus || exit 1

# DijkstraNet is published separately from the standard environments. Its
# guardrails-script.plutus is maintained in this repository and not fetched: the
# published script does not hash to the constitution script in its Conway
# genesis, and the committed one does.
mkdir -p dijkstra
for filename in config.json db-sync-config.json submit-api-config.json topology.json peer-snapshot.json byron-genesis.json shelley-genesis.json alonzo-genesis.json conway-genesis.json dijkstra-genesis.json tracer-config.json; do
	curl --fail --silent --show-error --location \
		"https://book.play.dev.cardano.org/environments-pre/dijkstra/$filename" \
		--output "dijkstra/$filename" || exit 1
	test -s "dijkstra/$filename" || exit 1
	sed -i 's/127\.0\.0\.1/0.0.0.0/g' "dijkstra/$filename"
done

for network in preview preprod mainnet; do
	baseurl=https://raw.githubusercontent.com/input-output-hk/mithril/refs/heads/main/mithril-infra/configuration
	prefix=release
	if [[ $network == "preview" ]]; then
	       prefix=pre-release
	fi
	cd $network && \
		for filename in ancillary.vkey genesis.vkey; do
			curl -sLo "$filename" "$baseurl/$prefix-$network/$filename" || exit 1
			test -s "$filename" || rm -f "$filename"
		done
		grep "404.*Not Found" -- ./*.vkey | cut -d: -f1 | sort -u | xargs rm -f
	cd ..
done

# config/devnet is maintained in this repository and is deliberately not
# fetched from cardano-scaling/hydra any more. It started as a copy of the
# hydra devnet, but it now diverges on protocol version, slot and epoch
# timing, and Plutus cost models, and re-fetching silently reverted all of
# that. The keys and the Dijkstra genesis are committed alongside it.

if [[ "${LEIOS_GO_BRR:-true}" == "true" ]]; then
	network=leios
	target=musashi
	baseurl=https://book.play.dev.cardano.org/environments-pre
	mkdir -p "$target"
	cd "$target" && \
		for filename in checkpoints.json config{,-bp}.json guardrails-script.plutus peer-snapshot.json topology{,-{genesis-mode,non-bootstrap-peers}}.json {byron,shelley,alonzo,conway,dijkstra}-genesis.json tracer-config.json; do
			curl -sL "$baseurl/$network/$filename" | sed \
				-e 's/127.0.0.1/0.0.0.0/' > "$filename" || exit 1
			test -s "$filename" || rm -f "$filename"
		done
		grep "404.*Not Found" -- ./*.json ./*.plutus 2>/dev/null | cut -d: -f1 | sort -u | xargs rm -f
	cd ..
fi
