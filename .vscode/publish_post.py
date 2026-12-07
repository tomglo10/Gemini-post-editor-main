import argparse
import os
import re
from pathlib import Path
from dotenv import load_dotenv
from google import genai
from google.genai import types
from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow
from googleapiclient.discovery import build
from pydantic import BaseModel

load_dotenv()

SCOPES = ["https://www.googleapis.com/auth/blogger"]
LOCAL_PORT = 8080
REDIRECT_URI = f"http://localhost:{LOCAL_PORT}/"


class BlogPost(BaseModel):
    title: str
    html_content: str
    labels: list[str]


def slugify(text: str) -> str:
    """Converts a title or topic into a safe lowercase filename slug."""
    slug = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    return slug or "blogger-preview"


def parse_args() -> argparse.Namespace:
    """Parses CLI arguments for topic, Markdown file, preview path, post ID, and publish mode."""
    parser = argparse.ArgumentParser(
        description="Draft or polish a post with Gemini, preview locally, and create or update on Blogger."
    )
    parser.add_argument(
        "topic",
        nargs="?",
        default="",
        help="Optional topic or title idea (can be omitted if --file is provided).",
    )
    parser.add_argument(
        "-f",
        "--file",
        dest="markdown_file",
        default="",
        help="Path to a local Markdown (.md) file containing draft notes to polish.",
    )
    parser.add_argument(
        "--notes",
        default="",
        help="Optional extra instructions, audience guidance, or key points.",
    )
    parser.add_argument(
        "-o",
        "--preview-file",
        default="",
        help="Custom output path for the local HTML preview (defaults to preview/<slug>.html).",
    )
    parser.add_argument(
        "--post-id",
        default="",
        help="Existing Blogger post ID to update in place instead of creating a new post.",
    )
    parser.add_argument(
        "--publish",
        action="store_true",
        help="Publish the post live immediately instead of saving as a draft.",
    )
    args = parser.parse_args()

    if not args.topic and not args.markdown_file:
        parser.error("Provide a topic or a --file path to a Markdown draft.")

    return args


def load_markdown_notes(file_path: str) -> str:
    """Reads a UTF-8 Markdown file from disk."""
    path = Path(file_path)
    if not path.is_file():
        raise FileNotFoundError(f"Markdown file not found: {path}")
    return path.read_text(encoding="utf-8")


def write_local_preview(post: BlogPost, preview_path: str = "", fallback_slug: str = "") -> Path:
    """Writes a local HTML preview file and returns its Path."""
    target = (
        Path(preview_path)
        if preview_path
        else Path("preview") / f"{slugify(post.title or fallback_slug)}.html"
    )
    target.parent.mkdir(parents=True, exist_ok=True)

    labels_display = ", ".join(post.labels) if post.labels else "None"
    document = (
        "<!DOCTYPE html>\n"
        '<html lang="en">\n'
        "<head>\n"
        '  <meta charset="utf-8">\n'
        f"  <title>Preview: {post.title}</title>\n"
        "  <style>\n"
        "    body { font-family: system-ui, sans-serif; max-width: 780px; margin: 2rem auto; padding: 0 1rem; line-height: 1.6; }\n"
        "    .meta { background: #f4f5f7; padding: 0.75rem 1rem; border-radius: 6px; margin-bottom: 1.5rem; font-size: 0.9rem; }\n"
        "  </style>\n"
        "</head>\n"
        "<body>\n"
        '  <div class="meta">\n'
        f"    <strong>Title:</strong> {post.title}<br>\n"
        f"    <strong>Labels:</strong> {labels_display}\n"
        "  </div>\n"
        "  <article>\n"
        f"{post.html_content}\n"
        "  </article>\n"
        "</body>\n"
        "</html>\n"
    )
    target.write_text(document, encoding="utf-8")
    return target


def confirm_upload(
    post: BlogPost, preview_path: Path, is_draft: bool, post_id: str = ""
) -> bool:
    """Prompts the user for explicit confirmation before calling the Blogger API."""
    mode = "DRAFT" if is_draft else "LIVE"
    operation = f"UPDATE POST {post_id} ({mode})" if post_id else f"CREATE NEW ({mode})"
    print("\n--- Ready to Sync with Blogger ---")
    print(f"Operation:    {operation}")
    print(f"Title:        {post.title}")
    print(f"Labels:       {', '.join(post.labels) if post.labels else 'None'}")
    print(f"Preview File: {preview_path.resolve()}")
    answer = input("Proceed with updating Blogger? [y/N]: ").strip().lower()
    return answer in {"y", "yes"}


def get_blogger_service() -> object:
    """Authenticates via OAuth 2.0 using a fixed local redirect URI."""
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
        with open("token.json", "w") as token_file:
            token_file.write(creds.to_json())

    return build("blogger", "v3", credentials=creds)


def draft_with_gemini(
    topic: str = "", notes: str = "", markdown_content: str = ""
) -> BlogPost:
    """Generates or polishes a structured title, HTML body, and labels via Gemini."""
    client = genai.Client()

    sections = []
    if topic:
        sections.append(f"Target Topic / Angle: {topic}")
    if notes:
        sections.append(f"Additional Instructions / Notes: {notes}")
    if markdown_content:
        sections.append(
            "Source Markdown Notes to Polish and Structure:\n"
            f"--- BEGIN MARKDOWN ---\n{markdown_content}\n--- END MARKDOWN ---"
        )

    prompt = (
        "\n\n".join(sections)
        + "\n\nPolish, organize, and expand the material into a clear, engaging Blogger post. "
        "Preserve accurate facts and key points from the source Markdown while improving flow, "
        "clarity, and readability.\n"
        "Format `html_content` using clean semantic HTML tags (<h2>, <h3>, <p>, "
        "<ul>, <li>, <ol>, <blockquote>, <code>, <strong>) suitable for Blogger. "
        "Do not include <html>, <head>, <body>, or an <h1> tag inside `html_content`."
    )

    response = client.models.generate_content(
        model="gemini-2.5-flash",
        contents=prompt,
        config=types.GenerateContentConfig(
            response_mime_type="application/json",
            response_schema=BlogPost,
            temperature=0.6,
        ),
    )

    return BlogPost.model_validate_json(response.text)


def sync_to_blogger(
    post: BlogPost, is_draft: bool = True, post_id: str = ""
) -> dict:
    """Creates a new post or updates an existing post by post ID on Blogger."""
    blog_id = os.environ["BLOGGER_BLOG_ID"]
    service = get_blogger_service()

    body = {
        "kind": "blogger#post",
        "blog": {"id": blog_id},
        "title": post.title,
        "content": post.html_content,
        "labels": post.labels,
    }

    if post_id:
        body["id"] = post_id
        return (
            service.posts()
            .update(
                blogId=blog_id,
                postId=post_id,
                body=body,
                publish=not is_draft,
                revert=is_draft,
            )
            .execute()
        )

    return (
        service.posts()
        .insert(blogId=blog_id, body=body, isDraft=is_draft)
        .execute()
    )


def main() -> None:
    args = parse_args()
    is_draft = not args.publish

    markdown_text = ""
    if args.markdown_file:
        print(f"Reading Markdown notes from: {args.markdown_file}")
        markdown_text = load_markdown_notes(args.markdown_file)

    print("Polishing and generating post with Gemini...")
    post = draft_with_gemini(
        topic=args.topic,
        notes=args.notes,
        markdown_content=markdown_text,
    )

    preview_path = write_local_preview(
        post=post,
        preview_path=args.preview_file,
        fallback_slug=args.topic or args.markdown_file,
    )
    print(f"Saved local HTML preview to: {preview_path}")

    if not confirm_upload(
        post=post,
        preview_path=preview_path,
        is_draft=is_draft,
        post_id=args.post_id,
    ):
        print("Upload cancelled. Your local HTML preview file has been kept.")
        return

    action_text = f"updating post {args.post_id}" if args.post_id else "creating a new post"
    print(f"Syncing '{post.title}' to Blogger ({action_text})...")
    result = sync_to_blogger(post, is_draft=is_draft, post_id=args.post_id)

    print(
        f"Done! Post ID: {result.get('id')} | "
        f"Status: {result.get('status')} | "
        f"URL: {result.get('url', 'N/A (draft)')}"
    )


if __name__ == "__main__":
    main()