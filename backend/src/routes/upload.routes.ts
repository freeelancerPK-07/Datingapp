import { Router } from 'express';
import multer from 'multer';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';

export const uploadRouter = Router();

const BUCKET_NAME = 'uploads';
const MAX_FILE_SIZE_BYTES = 5 * 1024 * 1024; // 5 MB
const MAX_MULTI_FILES = 6;
const ALLOWED_MIME_TYPES = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp',
]);

let _supabase: SupabaseClient | null = null;
function getSupabaseClient(): SupabaseClient {
  if (_supabase) return _supabase;
  const supabaseUrl = (process.env.SUPABASE_URL || '').trim();
  const supabaseKey = (process.env.SUPABASE_SERVICE_KEY || '').trim();
  if (!supabaseUrl || !supabaseKey) {
    throw new Error('SUPABASE_URL and SUPABASE_SERVICE_KEY environment variables are required for media uploads.');
  }
  _supabase = createClient(supabaseUrl, supabaseKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return _supabase;
}

const upload = multer({
  storage: multer.memoryStorage(),
  limits: {
    fileSize: MAX_FILE_SIZE_BYTES,
    files: MAX_MULTI_FILES,
  },
  fileFilter: (_req, file, cb) => {
    if (!ALLOWED_MIME_TYPES.has(file.mimetype.toLowerCase())) {
      cb(new Error('Only JPEG, PNG, and WebP images are allowed.'));
      return;
    }
    cb(null, true);
  },
});

function sanitizeFilename(name: string, extFallback = 'jpg'): string {
  const base = (name || `photo.${extFallback}`)
    .toLowerCase()
    .replace(/[^a-z0-9._-]/g, '_')
    .replace(/_+/g, '_');
  return base.includes('.') ? base : `${base}.${extFallback}`;
}

async function uploadBufferToSupabase(
  buffer: Buffer,
  originalName: string,
  contentType: string,
): Promise<{ publicUrl: string; storagePath: string }> {
  const supabase = getSupabaseClient();
  const ext = contentType.split('/')[1]?.replace('jpeg', 'jpg') || 'jpg';
  const cleanName = sanitizeFilename(originalName, ext);
  const storagePath = `creators/${Date.now()}-${cleanName}`;

  const { error } = await supabase.storage
    .from(BUCKET_NAME)
    .upload(storagePath, buffer, {
      contentType,
      upsert: false,
    });

  if (error) {
    throw new Error(`Supabase Storage upload failed: ${error.message}`);
  }

  const { data } = supabase.storage.from(BUCKET_NAME).getPublicUrl(storagePath);
  if (!data?.publicUrl) {
    throw new Error('Failed to generate public URL from Supabase Storage.');
  }

  return { publicUrl: data.publicUrl, storagePath };
}

/**
 * POST /api/v1/upload/image
 * Supports both multipart/form-data (via multer.memoryStorage, up to 6 photos)
 * and legacy JSON base64 payloads ({ image, data, filename }).
 * Uploads directly to Supabase Storage public bucket "uploads" and returns public https URL(s).
 */
uploadRouter.post('/image', (req, res, next) => {
  const contentType = req.headers['content-type'] || '';
  if (contentType.includes('multipart/form-data')) {
    upload.any()(req, res, (err: any) => {
      if (err) {
        return res.status(400).json({ success: false, error: err.message });
      }
      return next();
    });
  } else {
    return next();
  }
}, async (req, res) => {
  try {
    const files = (req.files as Express.Multer.File[] | undefined) || [];

    // 1. Multipart form-data upload (1 to 6 photos)
    if (files.length > 0) {
      if (files.length > MAX_MULTI_FILES) {
        return res.status(400).json({
          success: false,
          error: `Maximum ${MAX_MULTI_FILES} photos allowed per upload.`,
        });
      }

      const uploadedResults: Array<{ url: string; filename: string }> = [];
      for (const file of files) {
        if (!ALLOWED_MIME_TYPES.has(file.mimetype.toLowerCase())) {
          return res.status(400).json({
            success: false,
            error: `Unsupported file type: ${file.mimetype}. Only JPEG, PNG, and WebP are allowed.`,
          });
        }
        if (file.size > MAX_FILE_SIZE_BYTES) {
          return res.status(400).json({
            success: false,
            error: `File ${file.originalname} exceeds 5 MB limit.`,
          });
        }

        const { publicUrl, storagePath } = await uploadBufferToSupabase(
          file.buffer,
          file.originalname,
          file.mimetype,
        );
        uploadedResults.push({ url: publicUrl, filename: storagePath });
      }

      const primary = uploadedResults[0];
      return res.json({
        success: true,
        url: primary.url,
        relativeUrl: primary.url,
        filename: primary.filename,
        urls: uploadedResults.map((r) => r.url),
        files: uploadedResults,
      });
    }

    // 2. Legacy JSON base64 upload ({ image, data, filename })
    const { image, data, filename } = req.body || {};
    const rawImage = image || data;

    if (!rawImage || typeof rawImage !== 'string') {
      return res.status(400).json({ success: false, error: 'No image data provided' });
    }

    let mimeType = 'image/jpeg';
    let ext = 'jpg';
    let base64String = rawImage;

    const dataUrlMatch = rawImage.match(/^data:(image\/[a-zA-Z0-9+.-]+);base64,(.+)$/);
    if (dataUrlMatch) {
      mimeType = dataUrlMatch[1].toLowerCase();
      ext = mimeType.split('/')[1]?.replace('jpeg', 'jpg') || 'jpg';
      base64String = dataUrlMatch[2];
    } else if (filename && typeof filename === 'string' && filename.includes('.')) {
      const parsedExt = (filename.split('.').pop() || 'jpg').toLowerCase();
      ext = parsedExt === 'jpeg' ? 'jpg' : parsedExt;
      mimeType = ext === 'png' ? 'image/png' : (ext === 'webp' ? 'image/webp' : 'image/jpeg');
    }

    if (!ALLOWED_MIME_TYPES.has(mimeType)) {
      return res.status(400).json({
        success: false,
        error: 'Only JPEG, PNG, and WebP images are allowed.',
      });
    }

    const buffer = Buffer.from(base64String, 'base64');
    if (buffer.length > MAX_FILE_SIZE_BYTES) {
      return res.status(400).json({
        success: false,
        error: 'Image exceeds maximum allowed size of 5 MB.',
      });
    }

    const { publicUrl, storagePath } = await uploadBufferToSupabase(
      buffer,
      filename || `photo.${ext}`,
      mimeType,
    );

    console.log(`[UPLOAD] Saved to Supabase Storage: ${storagePath} (${(buffer.length / 1024).toFixed(1)} KB)`);

    return res.json({
      success: true,
      url: publicUrl,
      relativeUrl: publicUrl,
      filename: storagePath,
    });
  } catch (error: any) {
    console.error('[UPLOAD ERROR]:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
});

const ADMIN_AVATAR_MAX_BYTES = 2 * 1024 * 1024; // 2 MB
const ADMIN_AVATAR_MIME_TYPES = new Set(['image/jpeg', 'image/jpg', 'image/png']);

/**
 * POST /api/v1/upload/creator-avatar
 * Strict 2MB JPG/PNG upload endpoint for Admin Add/Edit Creator
 */
uploadRouter.post('/creator-avatar', async (req, res) => {
  try {
    const { imageBase64, filename } = req.body;
    if (!imageBase64 || typeof imageBase64 !== 'string') {
      return res.status(400).json({ success: false, error: 'No image data provided.' });
    }
    let mimeType = 'image/jpeg';
    let base64String = imageBase64;
    if (imageBase64.startsWith('data:')) {
      const matches = imageBase64.match(/^data:([A-Za-z0-9\-+/]+);base64,(.+)$/);
      if (!matches || matches.length !== 3) {
        return res.status(400).json({ success: false, error: 'Invalid image format.' });
      }
      mimeType = matches[1].toLowerCase();
      base64String = matches[2];
    }
    if (!ADMIN_AVATAR_MIME_TYPES.has(mimeType)) {
      return res.status(400).json({ success: false, error: 'Only JPG and PNG images are allowed.' });
    }
    const buffer = Buffer.from(base64String, 'base64');
    if (buffer.length > ADMIN_AVATAR_MAX_BYTES) {
      return res.status(400).json({ success: false, error: 'Creator photo must be 2 MB or smaller.' });
    }
    const ext = mimeType.includes('png') ? 'png' : 'jpg';
    const { publicUrl, storagePath } = await uploadBufferToSupabase(
      buffer,
      filename || `creator.${ext}`,
      mimeType,
    );
    return res.json({ success: true, url: publicUrl, filename: storagePath });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});
