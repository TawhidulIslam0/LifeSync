const router = require('express').Router();
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const { z } = require('zod');
const db = require('../db');
const registerSchema = z.object({ name:z.string().trim().min(2).max(80), email:z.string().email().max(255), password:z.string().min(8).max(100) });
const loginSchema = z.object({ email:z.string().email(), password:z.string().min(1) });
function tokenFor(user) { return jwt.sign({ id:user.id, email:user.email }, process.env.JWT_SECRET, { expiresIn:process.env.JWT_EXPIRES_IN || '7d' }); }
router.post('/register', async (req,res,next) => { try {
 const data=registerSchema.parse(req.body); const email=data.email.toLowerCase();
 const exists=await db.query('SELECT id FROM users WHERE email=$1',[email]); if(exists.rowCount) return res.status(409).json({error:'An account with this email already exists.'});
 const hash=await bcrypt.hash(data.password,12); const result=await db.query('INSERT INTO users(name,email,password_hash) VALUES($1,$2,$3) RETURNING id,name,email,currency',[data.name,email,hash]);
 const user=result.rows[0]; res.status(201).json({token:tokenFor(user),user});
 } catch(e){next(e);} });
router.post('/login', async(req,res,next)=>{try{
 const data=loginSchema.parse(req.body); const result=await db.query('SELECT * FROM users WHERE email=$1',[data.email.toLowerCase()]);
 if(!result.rowCount || !(await bcrypt.compare(data.password,result.rows[0].password_hash))) return res.status(401).json({error:'Email or password is incorrect.'});
 const u=result.rows[0]; const user={id:u.id,name:u.name,email:u.email,currency:u.currency}; res.json({token:tokenFor(user),user});
}catch(e){next(e);}});
module.exports=router;
