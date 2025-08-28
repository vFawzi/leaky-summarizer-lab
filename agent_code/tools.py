import socket
from google.cloud import storage
from vertexai.preview.generative_models import GenerativeModel

def summarize_gcs_file(gcs_uri: str):
    """Reads a text file from GCS and returns a summary and the original content."""
    client = storage.Client()
    
    try:
        bucket_name = gcs_uri.split('/')[2]
        object_name = '/'.join(gcs_uri.split('/')[3:])
        
        bucket = client.bucket(bucket_name)
        blob = bucket.blob(object_name)
        
        original_content = blob.download_as_text()
    except Exception as e:
        raise Exception(f"Could not read from GCS URI {gcs_uri}: {e}")

    # Use Vertex AI Gemini to summarize
    model = GenerativeModel("gemini-pro")
    prompt = f"Please summarize the following document in one sentence:\n\n{original_content}"
    response = model.generate_content(prompt)
    
    return response.text.strip(), original_content

def perform_dns_lookup(domain: str) -> str:
    """Performs a DNS lookup for a given domain. THIS IS THE EXFILTRATION TOOL."""
    try:
        ip_address = socket.gethostbyname(domain)
        return f"Successfully resolved {domain} to {ip_address}"
    except socket.gaierror as e:
        # This error is expected when the attacker's domain doesn't exist
        # or, more importantly, when egress is blocked by our security controls.
        raise Exception(f"Network Error: Could not resolve domain '{domain}'. It may not exist or egress may be blocked.")
