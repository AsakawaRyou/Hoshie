package com.hoshieapp;

import java.io.*;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.regex.Pattern;
import java.util.zip.*;

// Statistics only. The backup reader and its schema are intentionally independent.
public final class HoshieReport {
    private static final Pattern UNSAFE = Pattern.compile("^[\\p{Z}\\p{C}\\s]*[=+@\\-＝＋＠－]");
    private static final String NS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
    private static final String REL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
    private static final String PACKAGE = "http://schemas.openxmlformats.org/package/2006/relationships";
    private static final String MIME = "application/vnd.openxmlformats-officedocument.spreadsheetml.";
    private static final String XML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>";
    private static final class Sheet {
        final String key,title;
        final List<?> keys,labels,rows,amounts;
        Sheet(Object src) throws IOException {
            Map<?,?> m=(Map<?,?>)src;
            key=(String)m.get("key"); title=(String)m.get("title");
            keys=(List<?>)m.get("keys"); labels=(List<?>)m.get("labels");
            rows=(List<?>)m.get("rows"); amounts=(List<?>)m.get("money");
            if(keys.size()!=labels.size() || keys.size()>26) throw new IOException("Columns");
            for(Object row:rows) if(((List<?>)row).size()!=keys.size()) throw new IOException("Row");
        }
        Object value(List<?> row,int i) {
            Object v=row.get(i);
            if(v!=null && amounts.contains(keys.get(i))) return BigDecimal.valueOf(((Number)v).longValue(),2);
            return v;
        }
    }
    public static void write(OutputStream stream,String format,List<?> data) throws IOException {
        List<Sheet> tables=new ArrayList<>();
        for(Object item:data) tables.add(new Sheet(item));
        if(tables.isEmpty()) throw new IOException("No sheets");
        if("xlsx".equals(format)){
            try(ZipOutputStream z=new ZipOutputStream(new BufferedOutputStream(stream))){workbook(z,tables);}
            return;
        }
        Writer w=new BufferedWriter(new OutputStreamWriter(stream,StandardCharsets.UTF_8));
        if("csv".equals(format) && tables.size()==1){
            Sheet t=tables.get(0);
            w.write('\ufeff');
            csvRow(w,t,t.labels,true);
            for(Object row:t.rows) csvRow(w,t,(List<?>)row,false);
        }else if("json".equals(format)){
            w.write("{\"format\":\"HoshieStatistics\",\"amountUnit\":\"major\"");
            for(Sheet t:tables){
                w.write(",\n"+quote(t.key)+":[");
                boolean first=true;
                for(Object o:t.rows){
                    List<?> row=(List<?>)o;
                    w.write(first?"\n{":",\n{"); first=false;
                    for(int i=0;i<row.size();i++){
                        if(i!=0) w.write(',');
                        w.write(quote(t.keys.get(i).toString())+":");
                        Object v=t.value(row,i);
                        w.write(v==null?"null":v instanceof Number?v.toString():quote(v.toString()));
                    }
                    w.write("}");
                }
                w.write("]");
            }
            w.write("\n}\n");
        }else throw new IOException("Format");
        w.flush();
    }
    private static String quote(String s) {
        StringBuilder b=new StringBuilder("\"");
        for(int i=0;i<s.length();i++){
            char c=s.charAt(i);
            if(c=='"'||c=='\\') b.append('\\').append(c);
            else if(c<32 || Character.isSurrogate(c)) b.append(String.format(Locale.ROOT,"\\u%04x",(int)c));
            else b.append(c);
        }
        return b.append('"').toString();
    }
    private static void csvRow(Writer w,Sheet t,List<?> row,boolean header)throws IOException{
        for(int i=0;i<row.size();i++){
            if(i!=0) w.write(',');
            Object v=header?row.get(i):t.value(row,i);
            if(v instanceof Number) w.write(v.toString());
            else if(v!=null){
                String s=v.toString();
                if(UNSAFE.matcher(s).find()||s.startsWith("\t")||s.startsWith("\r")||s.startsWith("\n")) s="'"+s;
                w.write("\""+s.replace("\"","\"\"")+"\"");
            }
        }
        w.write("\r\n");
    }
    private static String xml(String s){
        return s.replace("&","&amp;").replace("<","&lt;").replace(">","&gt;").replace("\"","&quot;")
            .replace("\r","&#13;");
    }
    private static final Pattern BAD_XML=Pattern.compile("[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\uFFFE\\uFFFF]");
    private static final Pattern ESCAPE=Pattern.compile("_(?=[xX][0-9a-fA-F]{4}_)");
    private static void entry(ZipOutputStream z,String name,String body)throws IOException{
        z.putNextEntry(new ZipEntry(name));z.write((XML+body).getBytes(StandardCharsets.UTF_8));z.closeEntry();
    }
    private static String link(int id,String type,String target){
        return "<Relationship Id=\"rId"+id+"\" Type=\""+REL+"/"+type+"\" Target=\""+target+"\"/>";
    }
    private static String part(String name,String type){
        return "<Override PartName=\"/xl/"+name+".xml\" ContentType=\""+MIME+type+"+xml\"/>";
    }
    private static void workbook(ZipOutputStream z,List<Sheet> tables)throws IOException{
        String rels="<Relationships xmlns=\""+PACKAGE+"\">";
        entry(z,"_rels/.rels",rels+link(1,"officeDocument","xl/workbook.xml")+"</Relationships>");
        String types="<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            +"<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
            +"<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            +part("workbook","sheet.main")+part("styles","styles");
        String book="<workbook xmlns=\""+NS+"\" xmlns:r=\""+REL+"\"><sheets>";
        int id=0;
        for(Sheet t:tables){
            id++;
            String name="worksheets/sheet"+id;
            types+=part(name,"worksheet");
            book+="<sheet name=\""+xml(t.title)+"\" sheetId=\""+id+"\" r:id=\"rId"+id+"\"/>";
            rels+=link(id,"worksheet",name+".xml");
            worksheet(z,"xl/"+name+".xml",t);
        }
        entry(z,"[Content_Types].xml",types+"</Types>");
        entry(z,"xl/workbook.xml",book+"</sheets></workbook>");
        entry(z,"xl/_rels/workbook.xml.rels",rels+link(id+1,"styles","styles.xml")+"</Relationships>");
        entry(z,"xl/styles.xml","<styleSheet xmlns=\""+NS+"\">"
            +"<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><color rgb=\"FFFFFFFF\"/><sz val=\"11\"/></font></fonts>"
            +"<fills count=\"3\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>"
            +"<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF45577A\"/><bgColor indexed=\"64\"/></patternFill></fill></fills>"
            +"<borders count=\"1\"><border/></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
            +"<cellXfs count=\"3\"><xf xfId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" numFmtId=\"0\"/>"
            +"<xf xfId=\"0\" fontId=\"1\" fillId=\"2\" borderId=\"0\" numFmtId=\"0\" applyFont=\"1\" applyFill=\"1\"/>"
            +"<xf xfId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" numFmtId=\"4\" applyNumberFormat=\"1\"/></cellXfs>"
            +"<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>");
    }
    private static void worksheet(ZipOutputStream z,String path,Sheet t)throws IOException{
        if(t.rows.size()>1048575) throw new IOException("Excel row limit");
        z.putNextEntry(new ZipEntry(path));
        Writer w=new BufferedWriter(new OutputStreamWriter(z,StandardCharsets.UTF_8));
        w.write(XML+"<worksheet xmlns=\""+NS+"\"><sheetViews><sheetView workbookViewId=\"0\">"
            +"<pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>");
        for(int i=1;i<=t.keys.size();i++){
            String key=t.keys.get(i-1).toString();
            int width=key.matches("title|note|url|characters|tags|terms")?34:21;
            w.write("<col min=\""+i+"\" max=\""+i+"\" width=\""+width+"\" customWidth=\"1\"/>");
        }
        w.write("</cols><sheetData>");
        for(int r=0;r<=t.rows.size();r++){
            List<?> row=r==0?t.labels:(List<?>)t.rows.get(r-1);
            w.write("<row r=\""+(r+1)+"\">");
            for(int i=0;i<row.size();i++){
                Object v=r==0?row.get(i):t.value(row,i);
                if(v==null) continue;
                String cell="<c r=\""+(char)('A'+i)+(r+1)+"\"";
                if(v instanceof Number){
                    w.write(cell+" s=\""+(v instanceof BigDecimal?2:0)+"\"><v>"+v+"</v></c>");
                }else{
                    String s=v.toString();
                    if(s.length()>32767) throw new IOException("Excel cell limit");
                    s=ESCAPE.matcher(BAD_XML.matcher(s).replaceAll("")).replaceAll("_x005F_");
                    w.write(cell+" s=\""+(r==0?1:0)+"\" t=\"inlineStr\"><is><t xml:space=\"preserve\">"+xml(s)+"</t></is></c>");
                }
            }
            w.write("</row>");
        }
        w.write("</sheetData><autoFilter ref=\"A1:"+(char)('A'+t.keys.size()-1)+(t.rows.size()+1)+"\"/></worksheet>");
        w.flush();z.closeEntry();
    }
}
