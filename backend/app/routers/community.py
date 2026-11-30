"""Community discussion (Figure 3.6 prototype)."""
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from ..database import get_db
from ..models import CommunityPost, User
from ..schemas import PostIn, PostOut
from ..security import get_current_user

router = APIRouter(prefix="/community", tags=["community"])


def _out(p: CommunityPost, me: User) -> PostOut:
    return PostOut(
        post_id=p.post_id,
        title=p.title,
        body=p.body,
        author="Anonymous" if p.anonymous else p.author.name,
        mine=p.user_id == me.user_id,
        likes=p.likes,
        created_at=p.created_at,
    )


@router.get("/posts", response_model=list[PostOut])
def list_posts(sort: Literal["recent", "popular", "mine"] = "recent", user: User = Depends(get_current_user),
               db: Session = Depends(get_db)):
    q = select(CommunityPost)
    if sort == "mine":
        q = q.where(CommunityPost.user_id == user.user_id)
    order = CommunityPost.likes.desc() if sort == "popular" else CommunityPost.created_at.desc()
    return [_out(p, user) for p in db.scalars(q.order_by(order, CommunityPost.post_id.desc()).limit(100))]


@router.post("/posts", response_model=PostOut, status_code=201)
def create_post(body: PostIn, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    p = CommunityPost(user_id=user.user_id, title=body.title.strip(), body=body.body.strip(), anonymous=body.anonymous)
    db.add(p)
    db.commit()
    db.refresh(p)
    return _out(p, user)


@router.post("/posts/{post_id}/like", response_model=PostOut)
def like(post_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    p = db.get(CommunityPost, post_id)
    if not p:
        raise HTTPException(404, "Post not found")
    p.likes += 1
    db.commit()
    return _out(p, user)


@router.delete("/posts/{post_id}", status_code=204)
def delete_post(post_id: int, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    p = db.get(CommunityPost, post_id)
    if not p or p.user_id != user.user_id:
        raise HTTPException(404, "Post not found")
    db.delete(p)
    db.commit()
