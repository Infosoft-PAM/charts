import urllib.request
import yaml
import os

os.makedirs("/root/sources/edge-proxy/charts/crds", exist_ok=True)

urls = [
    "https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.1.0/standard-install.yaml",
    "https://github.com/envoyproxy/gateway/releases/download/v1.2.0/install.yaml"
]

all_crds = []

for url in urls:
    print(f"Downloading {url}...")
    req = urllib.request.urlopen(url)
    content = req.read().decode('utf-8')
    docs = yaml.safe_load_all(content)
    
    for doc in docs:
        if doc and doc.get("kind") == "CustomResourceDefinition":
            all_crds.append(doc)

print(f"Found {len(all_crds)} CRDs. Writing to file...")

with open("/root/sources/edge-proxy/charts/crds/all-crds.yaml", "w") as f:
    yaml.dump_all(all_crds, f)

print("Done.")
