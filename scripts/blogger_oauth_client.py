import argparse
import os
from dotenv import load_dotenv
from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow
from googleapiclient.discovery import build

load_dotenv()

SCOPES = [
    "https://www.googleapis.com/auth/blogger"
]
LOCAL_PORT = 8080
REDIRECT_URI = f"http://localhost:{LOCAL_PORT}/"


def get_blogger_service() -> object:
    """Authenticates via OAuth 2.0 and returns the Blogger API v3 client."""
    creds = None
    if os.path.exists("token.json"):
        creds = Credentials.from_authorized_user_file("token.json", SCOPES)

    if not creds or not creds.valid:
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
        else:
            flow = InstalledAppFlow.from_client_secrets_file(
                "client_secret.json",
                scopes=SCOPES,
                redirect_uri=REDIRECT_URI,
            )
            creds = flow.run_local_server(
                host="localhost",
                port=LOCAL_PORT,
                authorization_prompt_message=(
                    f"Opening browser for Google OAuth ({REDIRECT_URI})..."
                ),
                open_browser=True,
            )
        with open("token.json",
"w") as token_file:
            token_file.write(creds.to_json())

    return build("blogger",
"v3", credentials=creds)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="List recent Blogger posts with IDs, titles, statuses, and URLs."
    )
    parser.add_argument(
        "-n",
"--limit",
        type=int,
        default=20,
        help="Maximum number of posts to display (default: 20).",
    )
    parser.add_argument(
        "--status",
        choices=[
    "live",
    "draft",
    "scheduled"
],
        default=None,
        help="Optional post status filter: live, draft, or scheduled.",
    )
    parser.add_argument(
        "--order-by",
        choices=[
    "published",
    "updated"
],
        default="published",
        help="Sort order: published (default) or updated.",
    )
    return parser.parse_args()


def list_recent_posts(
    limit: int = 20, status: str | None = None, order_by: str = "published"
) -> None:
    blog_id = os.environ[
    "BLOGGER_BLOG_ID"
]
    service = get_blogger_service()

    posts_resource = service.posts()
    request = posts_resource.list(
        blogId=blog_id,
        maxResults=min(max(limit,
1),
100),
        status=status,
        orderBy=order_by,
        fetchBodies=False,
    )

    collected = []
    while request is not None and len(collected) < limit:
        response = request.execute()
        items = response.get("items",
[])
        for item in items:
            collected.append(item)
            if len(collected) >= limit:
                break
        if len(collected) < limit:
            request = posts_resource.list_next(request, response)
        else:
            request = None

    if not collected:
        print("No matching posts found.")
        return

    for idx, post in enumerate(collected, start=1):
        post_id = post.get("id",
"N/A")
        title = post.get("title",
"(Untitled)")
        post_status = post.get("status",
"UNKNOWN")
        url = post.get("url",
"N/A (draft)")
        published = post.get("published",
"")[
    : 10
]
        print(f"{idx:>2}. [{post_status}] ID: {post_id} | {published} | {title}")
        print(f"    URL: {url}")


if __name__ == "__main__":
    args = parse_args()
    list_recent_posts(limit=args.limit, status=args.status, order_by=args.order_by)