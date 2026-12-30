//! Local original PNG, with existing OFL Inter fonts.
use ab_glyph::{Font, FontRef, PxScale, ScaleFont, point};
use image::{Rgb, RgbImage};
use unicode_normalization::UnicodeNormalization;
const W:u32=1080;
const H:u32=1350;
const REGULAR:&[u8]=include_bytes!("../../../assets/fonts/Inter-Regular.ttf");
const BOLD:&[u8]=include_bytes!("../../../assets/fonts/Inter-SemiBold.ttf");
fn blend(p:&mut Rgb<u8>,color:[u8;3],a:f32) {
    for c in 0..3 { p.0[c]=(p.0[c] as f32*(1.0-a)+color[c] as f32*a).round() as u8; }
}
fn bg()->RgbImage {
    RgbImage::from_fn(W,H,|x,y| {
        let t=(x as f32/W as f32+y as f32/H as f32)*0.5;
        let mut p=Rgb([23+(35.0*t) as u8,20+(18.0*t) as u8,44+(44.0*t) as u8]);
        let inside=|cx:f32,cy:f32,r:f32| (x as f32-cx).powi(2)+(y as f32-cy).powi(2)<r*r;
        if inside(900.0,300.0,340.0) {blend(&mut p,[167,138,247],0.12);}
        if inside(160.0,1100.0,360.0) {blend(&mut p,[138,102,219],0.17);}
        p
    })
}
fn normalized(s:&str,font:&FontRef<'_>)->Vec<char>{
    s.nfc().filter(|c|!c.is_control()).take(160)
        .map(|c| if font.glyph_id(c).0!=0 {c}else{'?'}).collect()
}
fn line(img:&mut RgbImage,font:&FontRef<'_>,text:&str,y:f32,size:f32,color:[u8;3]){
    let scaled=font.as_scaled(PxScale::from(size));
    let mut chars=normalized(text,font);
    let width=|chars:&[char]|{
        let mut prev=None; let mut w=0.0;
        for c in chars {let id=font.glyph_id(*c);w+=prev.map_or(0.0,|p|scaled.kern(p,id))+scaled.h_advance(id);prev=Some(id);}
        w
    };
    if width(&chars)>896.0 {
        let dot=if font.glyph_id('…').0!=0 {'…'}else{'.'};
        while !chars.is_empty() && width(&chars)+scaled.h_advance(font.glyph_id(dot))>896.0 {chars.pop();}
        chars.push(dot);
    }
    let mut pos=92.0; let mut prev=None;
    for c in chars {
        let id=font.glyph_id(c); pos+=prev.map_or(0.0,|p|scaled.kern(p,id));
        if let Some(g)=font.outline_glyph(id.with_scale_and_position(PxScale::from(size),point(pos,y))) {
            let bounds=g.px_bounds();
            g.draw(|x,y,a| {
                let px=bounds.min.x as i32+x as i32; let py=bounds.min.y as i32+y as i32;
                if px>=0 && py>=0 && px<W as i32 && py<H as i32 {
                    blend(img.get_pixel_mut(px as u32,py as u32),color,a);
                }
            });
        }
        pos+=scaled.h_advance(id); prev=Some(id);
    }
}
pub(super) fn render(period:&str,label:&str,value:&str,note:&str,footer:&str)->std::io::Result<Vec<u8>>{
    let regular=FontRef::try_from_slice(REGULAR).map_err(std::io::Error::other)?;
    let bold=FontRef::try_from_slice(BOLD).map_err(std::io::Error::other)?;
    let mut img=bg();
    for (font,text,y,size,color) in [
        (&bold,"VYN · RECAP",155.0,46.0,[255,255,255]),
        (&regular,period,238.0,37.0,[204,198,217]),
        (&regular,label,480.0,36.0,[213,198,255]),
        (&bold,value,605.0,52.0,[255,255,255]),
        (&regular,note,694.0,33.0,[225,220,235]),
        (&regular,footer,1210.0,31.0,[194,185,210]),
    ] {line(&mut img,font,text,y,size,color);}
    let mut bytes=std::io::Cursor::new(Vec::new());
    img.write_to(&mut bytes,image::ImageFormat::Png).map_err(std::io::Error::other)?;
    Ok(bytes.into_inner())
}
#[cfg(test)]
mod tests{
    use super::*;
    #[test]fn actual_png_with_vietnamese_fallback(){
        let font=FontRef::try_from_slice(REGULAR).unwrap();
        assert_eq!(normalized("Đặng",&font).iter().collect::<String>(),"Đặng");
        assert_eq!(normalized("\u{10ffff}",&font),vec!['?']);
        let bytes=render("7 ngày","Thời gian nghe","Đặng · 123 phút","Nhạc đã nhập","Trên thiết bị").unwrap();
        assert_eq!(&bytes[..8],b"\x89PNG\r\n\x1a\n");
        let im=image::load_from_memory(&bytes).unwrap().into_rgb8();
        assert_eq!(im.dimensions(),(W,H));
        let plain=bg();
        assert!(im.enumerate_pixels().any(|(x,y,p)|x>=92 && y>450 && y<720 && p!=plain.get_pixel(x,y)));
    }
}
